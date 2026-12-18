import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/core/helpers/url_launcher.dart';
import 'package:appflowy/startup/tasks/rust_sdk.dart';
import 'package:appflowy/user/application/auth/android_native_google_auth.dart';
import 'package:appflowy/user/application/auth/auth_service.dart';
import 'package:appflowy/user/application/auth/backend_auth_service.dart';
import 'package:appflowy/user/application/auth/firebase_auth_rest_client.dart';
import 'package:appflowy/user/application/auth/firebase_config.dart';
import 'package:appflowy/user/application/auth/notely_access_approval_service.dart';
import 'package:appflowy/user/application/user_service.dart';
import 'package:appflowy_backend/log.dart';
import 'package:appflowy_backend/protobuf/flowy-error/code.pbenum.dart';
import 'package:appflowy_backend/protobuf/flowy-error/errors.pb.dart';
import 'package:appflowy_backend/protobuf/flowy-user/protobuf.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

class FirebaseSessionData {
  const FirebaseSessionData({
    required this.uid,
    required this.idToken,
    required this.refreshToken,
    required this.expiresAtMs,
    this.email = '',
    this.displayName = '',
  });

  factory FirebaseSessionData.fromJson(Map<String, dynamic> json) {
    return FirebaseSessionData(
      uid: (json['uid'] ?? '').toString(),
      idToken: (json['id_token'] ?? '').toString(),
      refreshToken: (json['refresh_token'] ?? '').toString(),
      expiresAtMs: (json['expires_at_ms'] as num?)?.toInt() ?? 0,
      email: (json['email'] ?? '').toString(),
      displayName: (json['display_name'] ?? '').toString(),
    );
  }

  final String uid;
  final String idToken;
  final String refreshToken;
  final int expiresAtMs;
  final String email;
  final String displayName;

  bool get isValid => uid.isNotEmpty && idToken.isNotEmpty;
  bool get isExpired =>
      DateTime.now().millisecondsSinceEpoch >= expiresAtMs - 60000;
}

/// Firebase Authentication service for offline-first Notely.
///
/// Platform-branched Google Sign-In:
/// - **Android:** Uses native Android Google Sign-In (`GoogleSignIn` with Web
///   `serverClientId`) + `firebase_auth` (and Identity Toolkit `signInWithIdp`
///   for refresh token capture). Never uses a localhost loopback HTTP server.
/// - **Linux / Desktop:** Preserves the local loopback HTTP server + Firebase
///   JS SDK in system browser so Linux sign-in continues working identically.
/// - **Email/Password, Verification, Reset, Email-Link & Security:** Uses
///   `FirebaseAuthRestClient` with 15-second timeouts on both platforms.
///
/// All signed-in flows write the exact same `<storage_path>/firebase_session.json`
/// so the Rust background sync engine (`firebase_sync.rs`) and post-login
/// workspace initialization behave identically across Android and desktop.
class FirebaseAuthService implements AuthService {
  FirebaseAuthService({
    FirebaseAuthRestClient? restClient,
    AndroidNativeGoogleAuth? androidGoogleAuth,
    NotelyAccessApprovalService? approvalService,
  })  : _restClient = restClient ?? FirebaseAuthRestClient(),
        _androidGoogleAuth = androidGoogleAuth ?? AndroidNativeGoogleAuth(),
        _approvalService = approvalService ?? NotelyAccessApprovalService();

  final BackendAuthService _localBackendAuth = BackendAuthService(
    AuthTypePB.Local,
  );
  final FirebaseAuthRestClient _restClient;
  final AndroidNativeGoogleAuth _androidGoogleAuth;
  final NotelyAccessApprovalService _approvalService;

  HttpServer? _pendingOAuthServer;
  Completer<Map<String, dynamic>>? _pendingOAuthCompleter;

  NotelyAccessApprovalService get approvalService => _approvalService;

  Future<void> cancelPendingOAuth() async {
    final completer = _pendingOAuthCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(const {'cancelled': true});
    }
    _pendingOAuthCompleter = null;
    final server = _pendingOAuthServer;
    _pendingOAuthServer = null;
    await server?.close(force: true);
  }

  String readProjectId() => FirebaseConfig.projectId;

  static const String _sessionFileName = 'firebase_session.json';

  static const String totpMfaSetupNote =
      'TOTP authenticator-app 2FA requires upgrading Firebase Authentication to '
      'Google Cloud Identity Platform in the Firebase Console (Authentication -> '
      'Settings -> User actions / Multi-factor authentication -> Enable TOTP). '
      'SMS OTP is out of scope.';

  Future<File> _sessionFile() async {
    final dir = await appFlowyApplicationDataDirectory();
    return File(p.join(dir.path, _sessionFileName));
  }

  Future<FirebaseSessionData?> readSavedSession() async {
    try {
      final file = await _sessionFile();
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final data =
          FirebaseSessionData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (!data.isValid) return null;
      if (data.isExpired && data.refreshToken.isNotEmpty) {
        try {
          final refreshed =
              await _restClient.refreshIdToken(data.refreshToken);
          await _saveSession(
            uid: refreshed.uid.isNotEmpty ? refreshed.uid : data.uid,
            idToken: refreshed.idToken,
            refreshToken: refreshed.refreshToken,
            expiresInSeconds: refreshed.expiresInSeconds,
            email: data.email,
            displayName: data.displayName,
          );
          return FirebaseSessionData(
            uid: refreshed.uid.isNotEmpty ? refreshed.uid : data.uid,
            idToken: refreshed.idToken,
            refreshToken: refreshed.refreshToken,
            expiresAtMs: DateTime.now().millisecondsSinceEpoch +
                (refreshed.expiresInSeconds * 1000),
            email: data.email,
            displayName: data.displayName,
          );
        } on NotelyAuthException catch (e) {
          Log.warn('[FirebaseAuth] Session refresh failed (${e.kind}): ${e.message}');
          if (e.kind == AuthFailureKind.requiresRecentLogin ||
              e.kind == AuthFailureKind.invalidCredentials) {
            return null;
          }
        } catch (e) {
          Log.warn('[FirebaseAuth] Session refresh skipped: $e');
        }
      }
      return data;
    } catch (e) {
      Log.error('[FirebaseAuth] Failed reading firebase_session.json: $e');
      return null;
    }
  }

  /// Forces an ID token refresh using the stored refresh token, regardless of
  /// local `expiresAtMs` clock skew. Returns `null` if no valid session or
  /// refresh token exists or if the refresh request fails.
  Future<FirebaseSessionData?> forceRefreshSession() async {
    try {
      final file = await _sessionFile();
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final data =
          FirebaseSessionData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (!data.isValid || data.refreshToken.isEmpty) return null;

      final refreshed = await _restClient.refreshIdToken(data.refreshToken);
      final uid = refreshed.uid.isNotEmpty ? refreshed.uid : data.uid;
      await _saveSession(
        uid: uid,
        idToken: refreshed.idToken,
        refreshToken: refreshed.refreshToken,
        expiresInSeconds: refreshed.expiresInSeconds,
        email: data.email,
        displayName: data.displayName,
      );
      return FirebaseSessionData(
        uid: uid,
        idToken: refreshed.idToken,
        refreshToken: refreshed.refreshToken,
        expiresAtMs: DateTime.now().millisecondsSinceEpoch +
            (refreshed.expiresInSeconds * 1000),
        email: data.email,
        displayName: data.displayName,
      );
    } catch (e) {
      Log.warn('[FirebaseAuth] Forced session refresh failed: $e');
      return null;
    }
  }

  Future<void> _saveSession({
    required String uid,
    required String idToken,
    required String refreshToken,
    required int expiresInSeconds,
    String? email,
    String? displayName,
  }) async {
    final file = await _sessionFile();
    final expiresAtMs =
        DateTime.now().millisecondsSinceEpoch + (expiresInSeconds * 1000);
    final payload = {
      'uid': uid,
      'id_token': idToken,
      'refresh_token': refreshToken,
      'expires_at_ms': expiresAtMs,
      'email': email ?? '',
      'display_name': displayName ?? '',
      'api_key': FirebaseConfig.apiKey,
      'project_id': FirebaseConfig.projectId,
    };
    await file.writeAsString(jsonEncode(payload));
  }

  Future<void> _clearSession() async {
    try {
      final file = await _sessionFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      Log.error('Failed to clear firebase_session.json: $e');
    }
  }

  Future<FlowyResult<UserProfilePB, FlowyError>> _ensureLocalWorkspaceUser({
    required String? displayName,
    required String? email,
  }) async {
    final existing = await UserBackendService.getCurrentUserProfile();
    final profileResult = await existing.fold(
      (profile) async => FlowyResult<UserProfilePB, FlowyError>.success(profile),
      (_) async => _localBackendAuth.signUpAsGuest(),
    );

    return profileResult.fold(
      (profile) async {
        final targetName =
            (displayName != null && displayName.trim().isNotEmpty)
                ? displayName.trim()
                : (email != null && email.contains('@')
                    ? email.split('@').first
                    : profile.name);
        if (targetName != profile.name ||
            (email != null && email.isNotEmpty && email != profile.email)) {
          await UserBackendService(userId: profile.id).updateUserProfile(
            name: targetName,
            email: email,
          );
          final refreshed = await UserBackendService.getCurrentUserProfile();
          return refreshed.fold(
            (updated) => FlowyResult.success(updated),
            (_) => FlowyResult.success(profile),
          );
        }
        return FlowyResult.success(profile);
      },
      (err) => FlowyResult.failure(err),
    );
  }

  FlowyError _authError(String message) {
    return FlowyError.create()
      ..code = ErrorCode.UserUnauthorized
      ..msg = message;
  }

  FlowyError _fromAuthException(NotelyAuthException e) {
    final prefix = switch (e.kind) {
      AuthFailureKind.cancelled => 'Cancelled: ',
      AuthFailureKind.network => 'Network error: ',
      AuthFailureKind.developerConfig => 'Configuration error: ',
      AuthFailureKind.requiresRecentLogin => 'Re-authentication required: ',
      _ => '',
    };
    final msg = e.message.startsWith(prefix) ? e.message : '$prefix${e.message}';
    return _authError(msg);
  }

  Future<FlowyError?> _enforceOwnerVerification({
    required String uid,
    required String idToken,
    String? email,
    String? displayName,
  }) async {
    final check = await _approvalService.verifyOrRequestAccess(
      uid: uid,
      idToken: idToken,
      email: email ?? '',
      displayName: displayName ?? '',
    );
    if (check.status == AccessApprovalStatus.approved) {
      return null;
    }
    await _clearSession();
    final msg = check.message.isNotEmpty
        ? check.message
        : '${NotelyAccessApprovalService.approvalRequiredPrefix}'
            'Owner verification is required before signing in.';
    return _authError(msg);
  }

  /// Background startup check: revokes cached session if owner rejected/removed approval.
  Future<void> verifyCachedSessionInBackground() async {
    final session = await readSavedSession();
    if (session == null || _approvalService.isBootstrapOwner(session.uid)) {
      return;
    }
    final check = await _approvalService.verifyOrRequestAccess(
      uid: session.uid,
      idToken: session.idToken,
      email: session.email,
      displayName: session.displayName,
      submitRequestIfUnapproved: false,
    );
    if (check.status == AccessApprovalStatus.pendingApproval ||
        check.status == AccessApprovalStatus.rejected) {
      Log.warn('[FirebaseAuth] Revoking unapproved cached session for ${session.uid}');
      await _clearSession();
    }
  }

  @override
  Future<FlowyResult<UserProfilePB, FlowyError>> signUpWithOAuth({
    required String platform,
    Map<String, String> params = const {},
  }) async {
    if (Platform.isAndroid) {
      return _signUpWithGoogleAndroid();
    }
    if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
      return _signUpWithOAuthDesktopLoopback();
    }
    Log.error('[FirebaseAuth] Unsupported OAuth platform: ${Platform.operatingSystem}');
    return FlowyResult.failure(
      _authError(
        'Google OAuth sign-in is unsupported on ${Platform.operatingSystem}.',
      ),
    );
  }

  Future<FlowyResult<UserProfilePB, FlowyError>> _signUpWithGoogleAndroid() async {
    try {
      Log.info('[FirebaseAuth] Starting Android native Google Sign-In');
      final res = await _androidGoogleAuth.signIn();
      final b = res.tokenBundle;
      final blocked = await _enforceOwnerVerification(
        uid: b.uid,
        idToken: b.idToken,
        email: b.email,
        displayName: b.displayName,
      );
      if (blocked != null) {
        return FlowyResult.failure(blocked);
      }
      await _saveSession(
        uid: b.uid,
        idToken: b.idToken,
        refreshToken: b.refreshToken,
        expiresInSeconds: b.expiresInSeconds,
        email: b.email,
        displayName: b.displayName,
      );
      Log.info('[FirebaseAuth] Android Google Sign-In succeeded for uid=${b.uid}');
      return _ensureLocalWorkspaceUser(
        displayName: b.displayName,
        email: b.email,
      );
    } on NotelyAuthException catch (e) {
      Log.error('[FirebaseAuth] Android Google Sign-In failed (${e.kind}): ${e.message}');
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      Log.error('[FirebaseAuth] Android Google Sign-In unexpected error: $e');
      return FlowyResult.failure(
        _fromAuthException(
          FirebaseAuthRestClient.classifyGoogleSignInException(e),
        ),
      );
    }
  }

  /// Desktop-only (Linux/macOS/Windows) Google OAuth via loopback HTTP + browser.
  Future<FlowyResult<UserProfilePB, FlowyError>>
      _signUpWithOAuthDesktopLoopback() async {
    await cancelPendingOAuth();
    HttpServer? server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = server.port;
      final completer = Completer<Map<String, dynamic>>();
      _pendingOAuthServer = server;
      _pendingOAuthCompleter = completer;

      server.listen((HttpRequest request) async {
        try {
          if (request.method == 'GET' && request.uri.path == '/') {
            request.response.headers.contentType = ContentType.html;
            request.response.write(buildDesktopGoogleSignInHtml(port));
            await request.response.close();
          } else if (request.method == 'POST' &&
              request.uri.path == '/callback') {
            final body = await utf8.decoder.bind(request).join();
            final data = jsonDecode(body) as Map<String, dynamic>;
            request.response.headers.contentType = ContentType.json;
            request.response.write(jsonEncode({'ok': true}));
            await request.response.close();
            if (!completer.isCompleted) {
              completer.complete(data);
            }
          } else {
            request.response.statusCode = HttpStatus.notFound;
            await request.response.close();
          }
        } catch (e) {
          if (!completer.isCompleted) {
            completer.completeError(e);
          }
        }
      });

      final authUri = Uri.parse('http://localhost:$port/');
      final launched = await afLaunchUri(
        authUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        return FlowyResult.failure(
          _authError('Could not open browser for Google Sign-In'),
        );
      }

      final payload = await completer.future.timeout(
        const Duration(minutes: 5),
      );
      if (payload['cancelled'] == true) {
        return FlowyResult.failure(
          _authError('Cancelled: Google Sign-In was cancelled.'),
        );
      }
      if (payload['error'] != null) {
        return FlowyResult.failure(_authError(payload['error'].toString()));
      }

      final uid = payload['uid'] as String? ?? '';
      final idToken = payload['idToken'] as String? ?? '';
      final refreshToken = payload['refreshToken'] as String? ?? '';
      final email = payload['email'] as String?;
      final displayName = payload['displayName'] as String?;

      if (uid.isEmpty || idToken.isEmpty) {
        return FlowyResult.failure(
          _authError('Missing Firebase credentials from Google Sign-In'),
        );
      }

      final blocked = await _enforceOwnerVerification(
        uid: uid,
        idToken: idToken,
        email: email,
        displayName: displayName,
      );
      if (blocked != null) {
        return FlowyResult.failure(blocked);
      }

      await _saveSession(
        uid: uid,
        idToken: idToken,
        refreshToken: refreshToken,
        expiresInSeconds: 3600,
        email: email,
        displayName: displayName,
      );

      return _ensureLocalWorkspaceUser(
        displayName: displayName,
        email: email,
      );
    } on TimeoutException {
      return FlowyResult.failure(
        _authError('Network error: Desktop browser sign-in timed out.'),
      );
    } catch (e) {
      Log.error('[FirebaseAuth] Desktop loopback Google Sign-In failed: $e');
      return FlowyResult.failure(_authError('Google Sign-In failed: $e'));
    } finally {
      _pendingOAuthCompleter = null;
      _pendingOAuthServer = null;
      await server?.close(force: true);
    }
  }

  /// Obtains Google tokens via the platform desktop browser page (for re-auth/linking).
  Future<Map<String, dynamic>?> _obtainDesktopGoogleTokens() async {
    await cancelPendingOAuth();
    HttpServer? server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = server.port;
      final completer = Completer<Map<String, dynamic>>();
      _pendingOAuthServer = server;
      _pendingOAuthCompleter = completer;
      server.listen((HttpRequest request) async {
        if (request.method == 'GET' && request.uri.path == '/') {
          request.response.headers.contentType = ContentType.html;
          request.response.write(
            buildDesktopGoogleSignInHtml(port, includeOAuthToken: true),
          );
          await request.response.close();
        } else if (request.method == 'POST' && request.uri.path == '/callback') {
          final body = await utf8.decoder.bind(request).join();
          final data = jsonDecode(body) as Map<String, dynamic>;
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode({'ok': true}));
          await request.response.close();
          if (!completer.isCompleted) completer.complete(data);
        } else {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
        }
      });
      final launched = await afLaunchUri(
        Uri.parse('http://localhost:$port/'),
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        return null;
      }
      final res = await completer.future.timeout(const Duration(minutes: 2));
      if (res['cancelled'] == true) return null;
      return res;
    } finally {
      _pendingOAuthCompleter = null;
      _pendingOAuthServer = null;
      await server?.close(force: true);
    }
  }

  @override
  Future<FlowyResult<GotrueTokenResponsePB, FlowyError>>
      signInWithEmailPassword({
    required String email,
    required String password,
    Map<String, String> params = const {},
  }) async {
    try {
      final bundle = await _restClient.signInWithPassword(
        email: email,
        password: password,
      );

      final blocked = await _enforceOwnerVerification(
        uid: bundle.uid,
        idToken: bundle.idToken,
        email: email.trim(),
        displayName: bundle.displayName,
      );
      if (blocked != null) {
        return FlowyResult.failure(blocked);
      }

      await _saveSession(
        uid: bundle.uid,
        idToken: bundle.idToken,
        refreshToken: bundle.refreshToken,
        expiresInSeconds: bundle.expiresInSeconds,
        email: email.trim(),
        displayName: bundle.displayName,
      );

      await _ensureLocalWorkspaceUser(
        displayName: bundle.displayName,
        email: email.trim(),
      );

      final response = GotrueTokenResponsePB.create()
        ..accessToken = bundle.idToken
        ..refreshToken = bundle.refreshToken
        ..tokenType = 'bearer'
        ..expiresIn = Int64(bundle.expiresInSeconds);
      return FlowyResult.success(response);
    } on NotelyAuthException catch (e) {
      Log.error('[FirebaseAuth] Email sign-in failed (${e.kind}): ${e.message}');
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      Log.error('[FirebaseAuth] Email sign-in error: $e');
      return FlowyResult.failure(_authError('Sign-in failed: $e'));
    }
  }

  @override
  Future<FlowyResult<UserProfilePB, FlowyError>> signUp({
    required String name,
    required String email,
    required String password,
    Map<String, String> params = const {},
  }) async {
    try {
      final bundle = await _restClient.signUpWithEmailPassword(
        email: email,
        password: password,
        displayName: name,
      );

      // Fire-and-forget verification email so new email users can verify immediately.
      unawaited(
        _restClient.sendEmailVerification(bundle.idToken).catchError((e) {
          Log.warn('[FirebaseAuth] Verification email deferred: $e');
        }),
      );

      final blocked = await _enforceOwnerVerification(
        uid: bundle.uid,
        idToken: bundle.idToken,
        email: email.trim(),
        displayName: name,
      );
      if (blocked != null) {
        return FlowyResult.failure(blocked);
      }

      await _saveSession(
        uid: bundle.uid,
        idToken: bundle.idToken,
        refreshToken: bundle.refreshToken,
        expiresInSeconds: bundle.expiresInSeconds,
        email: email.trim(),
        displayName: name,
      );

      return _ensureLocalWorkspaceUser(
        displayName: name,
        email: email.trim(),
      );
    } on NotelyAuthException catch (e) {
      Log.error('[FirebaseAuth] Sign-up failed (${e.kind}): ${e.message}');
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      Log.error('[FirebaseAuth] Sign-up error: $e');
      return FlowyResult.failure(_authError('Sign-up failed: $e'));
    }
  }

  @override
  Future<FlowyResult<UserProfilePB, FlowyError>> signUpAsGuest({
    Map<String, String> params = const {},
  }) async {
    await _clearSession();
    return _localBackendAuth.signUpAsGuest(params: params);
  }

  /// Sends a Firebase Passwordless Email Sign-In Link (works on Android + Linux).
  @override
  Future<FlowyResult<void, FlowyError>> signInWithMagicLink({
    required String email,
    Map<String, String> params = const {},
  }) async {
    try {
      await _restClient.sendSignInLinkToEmail(email: email);
      return FlowyResult.success(null);
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(
        _authError('Could not send sign-in link: $e'),
      );
    }
  }

  /// Completes Passwordless Email Link sign-in from an `oobCode` or pasted URL.
  Future<FlowyResult<UserProfilePB, FlowyError>> completeEmailLinkSignIn({
    required String email,
    required String oobCodeOrLink,
  }) async {
    try {
      final code = extractOobCode(oobCodeOrLink);
      if (code.isEmpty) {
        return FlowyResult.failure(
          _authError('Paste the full sign-in link or its oobCode parameter.'),
        );
      }
      final bundle = await _restClient.signInWithEmailLink(
        email: email,
        oobCode: code,
      );
      final blocked = await _enforceOwnerVerification(
        uid: bundle.uid,
        idToken: bundle.idToken,
        email: email.trim(),
        displayName: bundle.displayName,
      );
      if (blocked != null) {
        return FlowyResult.failure(blocked);
      }
      await _saveSession(
        uid: bundle.uid,
        idToken: bundle.idToken,
        refreshToken: bundle.refreshToken,
        expiresInSeconds: bundle.expiresInSeconds,
        email: email.trim(),
        displayName: bundle.displayName,
      );
      return _ensureLocalWorkspaceUser(
        displayName: bundle.displayName,
        email: email.trim(),
      );
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(_authError('Email-link sign-in failed: $e'));
    }
  }

  static String extractOobCode(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.contains('://') && !trimmed.contains('oobCode=')) {
      return trimmed;
    }
    final uri = Uri.tryParse(trimmed);
    return uri?.queryParameters['oobCode'] ?? '';
  }

  @override
  Future<FlowyResult<GotrueTokenResponsePB, FlowyError>> signInWithPasscode({
    required String email,
    required String passcode,
  }) async {
    return FlowyResult.failure(
      _authError(
        'Firebase does not include built-in numeric email OTP codes. Use Email Link sign-in, Google Sign-In, or Email/Password.',
      ),
    );
  }

  Future<FlowyResult<void, FlowyError>> sendPasswordResetEmail(
    String email,
  ) async {
    try {
      await _restClient.sendPasswordResetEmail(email);
      return FlowyResult.success(null);
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(_authError('Password reset failed: $e'));
    }
  }

  Future<FlowyResult<void, FlowyError>> sendEmailVerification() async {
    final session = await readSavedSession();
    if (session == null) {
      return FlowyResult.failure(
        _authError('Sign in with Firebase first to send verification.'),
      );
    }
    try {
      await _restClient.sendEmailVerification(session.idToken);
      return FlowyResult.success(null);
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(
        _authError('Failed sending verification email: $e'),
      );
    }
  }

  Future<FlowyResult<FirebaseAccountInfo, FlowyError>> fetchAccountInfo() async {
    final session = await readSavedSession();
    if (session == null) {
      return FlowyResult.failure(
        _authError('Not signed in to a Firebase account (offline local mode).'),
      );
    }
    try {
      final info = await _restClient.lookupAccount(session.idToken);
      return FlowyResult.success(info);
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(
        _authError('Could not load account details: $e'),
      );
    }
  }

  Future<FlowyResult<String, FlowyError>> reauthenticateWithPassword({
    required String email,
    required String password,
  }) async {
    try {
      final bundle = await _restClient.signInWithPassword(
        email: email,
        password: password,
      );
      await _saveSession(
        uid: bundle.uid,
        idToken: bundle.idToken,
        refreshToken: bundle.refreshToken,
        expiresInSeconds: bundle.expiresInSeconds,
        email: bundle.email ?? email,
        displayName: bundle.displayName,
      );
      return FlowyResult.success(bundle.idToken);
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(_authError('Re-authentication failed: $e'));
    }
  }

  Future<FlowyResult<String, FlowyError>> reauthenticateWithGoogle() async {
    try {
      if (Platform.isAndroid) {
        final res = await _androidGoogleAuth.signIn(forceAccountPicker: true);
        final b = res.tokenBundle;
        await _saveSession(
          uid: b.uid,
          idToken: b.idToken,
          refreshToken: b.refreshToken,
          expiresInSeconds: b.expiresInSeconds,
          email: b.email,
          displayName: b.displayName,
        );
        return FlowyResult.success(b.idToken);
      } else if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
        final payload = await _obtainDesktopGoogleTokens();
        final idToken = payload?['idToken'] as String? ?? '';
        final uid = payload?['uid'] as String? ?? '';
        final refreshToken = payload?['refreshToken'] as String? ?? '';
        if (idToken.isEmpty || uid.isEmpty) {
          return FlowyResult.failure(
            _authError('Google re-authentication did not return a session.'),
          );
        }
        await _saveSession(
          uid: uid,
          idToken: idToken,
          refreshToken: refreshToken,
          expiresInSeconds: 3600,
          email: payload?['email'] as String?,
          displayName: payload?['displayName'] as String?,
        );
        return FlowyResult.success(idToken);
      }
      return FlowyResult.failure(_authError('Unsupported platform.'));
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(
        _fromAuthException(
          FirebaseAuthRestClient.classifyGoogleSignInException(e),
        ),
      );
    }
  }

  Future<FlowyResult<FirebaseAccountInfo, FlowyError>> linkEmailAndPassword({
    required String freshIdToken,
    required String email,
    required String password,
  }) async {
    try {
      final b = await _restClient.linkEmailPassword(
        idToken: freshIdToken,
        email: email,
        password: password,
      );
      await _saveSession(
        uid: b.uid,
        idToken: b.idToken,
        refreshToken: b.refreshToken,
        expiresInSeconds: b.expiresInSeconds,
        email: email.trim(),
        displayName: b.displayName,
      );
      final info = await _restClient.lookupAccount(b.idToken);
      return FlowyResult.success(info);
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(_authError('Failed to link email/password: $e'));
    }
  }

  Future<FlowyResult<FirebaseAccountInfo, FlowyError>> linkGoogleAccount({
    required String freshIdToken,
  }) async {
    try {
      String? googleIdToken;
      String? googleAccessToken;
      if (Platform.isAndroid) {
        final token = await _androidGoogleAuth.obtainFreshGoogleTokenForReauth();
        googleIdToken = token.idToken;
        googleAccessToken = token.accessToken;
      } else if (Platform.isLinux || Platform.isMacOS || Platform.isWindows) {
        final payload = await _obtainDesktopGoogleTokens();
        googleIdToken = payload?['googleIdToken'] as String?;
        googleAccessToken = payload?['googleAccessToken'] as String?;
      }
      if (googleIdToken == null || googleIdToken.isEmpty) {
        return FlowyResult.failure(
          _authError('Could not obtain Google OAuth ID token for linking.'),
        );
      }
      final b = await _restClient.signInWithGoogleIdToken(
        googleIdToken: googleIdToken,
        googleAccessToken: googleAccessToken,
        existingIdToken: freshIdToken,
      );
      await _saveSession(
        uid: b.uid,
        idToken: b.idToken,
        refreshToken: b.refreshToken,
        expiresInSeconds: b.expiresInSeconds,
        email: b.email,
        displayName: b.displayName,
      );
      final info = await _restClient.lookupAccount(b.idToken);
      return FlowyResult.success(info);
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(_authError('Failed linking Google account: $e'));
    }
  }

  Future<FlowyResult<FirebaseAccountInfo, FlowyError>> unlinkProvider({
    required String freshIdToken,
    required String providerId,
  }) async {
    try {
      final info = await _restClient.unlinkProvider(
        idToken: freshIdToken,
        providerId: providerId,
      );
      return FlowyResult.success(info);
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(_authError('Failed unlinking provider: $e'));
    }
  }

  Future<FlowyResult<void, FlowyError>> changeEmail({
    required String freshIdToken,
    required String newEmail,
  }) async {
    try {
      final b = await _restClient.changeEmail(
        idToken: freshIdToken,
        newEmail: newEmail,
      );
      await _saveSession(
        uid: b.uid,
        idToken: b.idToken,
        refreshToken: b.refreshToken,
        expiresInSeconds: b.expiresInSeconds,
        email: newEmail.trim(),
        displayName: b.displayName,
      );
      await _ensureLocalWorkspaceUser(
        displayName: b.displayName,
        email: newEmail.trim(),
      );
      return FlowyResult.success(null);
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(_authError('Failed changing email: $e'));
    }
  }

  Future<FlowyResult<void, FlowyError>> changePassword({
    required String freshIdToken,
    required String newPassword,
  }) async {
    try {
      final b = await _restClient.changePassword(
        idToken: freshIdToken,
        newPassword: newPassword,
      );
      final session = await readSavedSession();
      await _saveSession(
        uid: b.uid.isNotEmpty ? b.uid : (session?.uid ?? ''),
        idToken: b.idToken.isNotEmpty ? b.idToken : freshIdToken,
        refreshToken: b.refreshToken.isNotEmpty
            ? b.refreshToken
            : (session?.refreshToken ?? ''),
        expiresInSeconds: b.expiresInSeconds,
        email: session?.email,
        displayName: session?.displayName,
      );
      return FlowyResult.success(null);
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(_authError('Failed changing password: $e'));
    }
  }

  Future<FlowyResult<void, FlowyError>> deleteFirebaseAccount({
    required String freshIdToken,
  }) async {
    try {
      await _restClient.deleteAccount(freshIdToken);
      await _clearSession();
      if (Platform.isAndroid) {
        await _androidGoogleAuth.signOut();
      }
      return FlowyResult.success(null);
    } on NotelyAuthException catch (e) {
      return FlowyResult.failure(_fromAuthException(e));
    } catch (e) {
      return FlowyResult.failure(_authError('Failed deleting account: $e'));
    }
  }

  @override
  Future<void> signOut() async {
    await _clearSession();
    if (Platform.isAndroid) {
      await _androidGoogleAuth.signOut();
    }
    await _localBackendAuth.signOut();
  }

  @override
  Future<FlowyResult<UserProfilePB, FlowyError>> getUser() async {
    return UserBackendService.getCurrentUserProfile();
  }

  @visibleForTesting
  static String buildDesktopGoogleSignInHtml(
    int port, {
    bool includeOAuthToken = false,
  }) {
    return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Notely — Sign in with Google</title>
  <style>
    body { font-family: system-ui, sans-serif; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; padding: 16px; box-sizing: border-box; background: #111827; color: #f9fafb; }
    .card { background: #1f2937; padding: 32px; border-radius: 12px; text-align: center; max-width: 420px; width: 100%; box-shadow: 0 10px 25px rgba(0,0,0,.4); }
    button { background: #1A6DC4; color: white; border: none; padding: 12px 20px; border-radius: 8px; font-size: 15px; cursor: pointer; margin-top: 16px; font-weight: 600; }
    button:hover { background: #1558a0; }
    button:disabled { opacity: 0.6; cursor: wait; }
    .secondary { background: transparent; color: #93c5fd; font-size: 13px; padding: 6px 10px; margin-top: 8px; font-weight: 500; }
    .secondary:hover { background: rgba(255,255,255,0.06); }
    #status { color: #d1d5db; margin-top: 12px; font-size: 14px; line-height: 1.45; }
  </style>
  <script src="https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js"></script>
  <script src="https://www.gstatic.com/firebasejs/10.14.1/firebase-auth-compat.js"></script>
</head>
<body>
  <div class="card">
    <h2>Sign in to Notely</h2>
    <p id="status">Opening Google Sign-In...</p>
    <button id="btn" onclick="startSignIn(true)">Continue with Google</button>
    <br />
    <button id="redirectBtn" class="secondary" onclick="startRedirectSignIn()">Having trouble? Use redirect sign-in</button>
  </div>
  <script>
    firebase.initializeApp({
      apiKey: "${FirebaseConfig.apiKey}",
      authDomain: "${FirebaseConfig.authDomain}",
      projectId: "${FirebaseConfig.projectId}",
      appId: "${FirebaseConfig.appId}"
    });

    function createProvider() {
      const provider = new firebase.auth.GoogleAuthProvider();
      provider.setCustomParameters({ prompt: 'select_account' });
      return provider;
    }

    async function sendUserToApp(user, oauthCred) {
      const status = document.getElementById('status');
      const btn = document.getElementById('btn');
      const redirectBtn = document.getElementById('redirectBtn');
      btn.disabled = true;
      redirectBtn.style.display = 'none';
      status.textContent = 'Completing sign-in and sending session to Notely...';
      const idToken = await user.getIdToken(true);
      const body = {
        uid: user.uid,
        idToken: idToken,
        refreshToken: user.refreshToken,
        email: user.email,
        displayName: user.displayName,
        photoUrl: user.photoURL
      };
      if (${includeOAuthToken ? 'true' : 'false'} && oauthCred) {
        body.googleIdToken = oauthCred.idToken || '';
        body.googleAccessToken = oauthCred.accessToken || '';
      }
      const resp = await fetch('/callback', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body)
      });
      if (!resp.ok) {
        throw new Error('Callback failed with status ' + resp.status);
      }
      status.textContent = 'Signed in! You can close this tab and return to Notely.';
      btn.style.display = 'none';
    }

    async function handleLoad() {
      const status = document.getElementById('status');
      try {
        const redirectResult = await firebase.auth().getRedirectResult();
        if (redirectResult && redirectResult.user) {
          await sendUserToApp(redirectResult.user, redirectResult.credential);
          return;
        }
      } catch (err) {
        status.textContent = 'Sign-in error: ' + (err.message || err);
        return;
      }
      await startSignIn(false);
    }

    async function startSignIn(manualClick) {
      const status = document.getElementById('status');
      const btn = document.getElementById('btn');
      btn.disabled = true;
      try {
        status.textContent = 'Waiting for Google authentication in popup...';
        const result = await firebase.auth().signInWithPopup(createProvider());
        await sendUserToApp(result.user, result.credential);
      } catch (err) {
        btn.disabled = false;
        if (err && (err.code === 'auth/popup-blocked' || err.code === 'auth/cancelled-popup-request')) {
          status.textContent = 'Your browser blocked the automatic popup. Click "Continue with Google" below to sign in.';
          return;
        }
        status.textContent = 'Sign-in failed: ' + (err.message || err) + '. Click "Continue with Google" to retry.';
      }
    }

    async function startRedirectSignIn() {
      const status = document.getElementById('status');
      try {
        status.textContent = 'Redirecting to Google Sign-In...';
        await firebase.auth().signInWithRedirect(createProvider());
      } catch (err) {
        status.textContent = 'Redirect sign-in error: ' + (err.message || err);
      }
    }

    window.addEventListener('load', handleLoad);
  </script>
</body>
</html>''';
  }
}
