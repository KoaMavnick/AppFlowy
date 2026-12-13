import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/core/helpers/url_launcher.dart';
import 'package:appflowy/startup/tasks/rust_sdk.dart';
import 'package:appflowy/user/application/auth/auth_service.dart';
import 'package:appflowy/user/application/auth/backend_auth_service.dart';
import 'package:appflowy/user/application/auth/firebase_config.dart';
import 'package:appflowy/user/application/user_service.dart';
import 'package:appflowy_backend/log.dart';
import 'package:appflowy_backend/protobuf/flowy-error/code.pbenum.dart';
import 'package:appflowy_backend/protobuf/flowy-error/errors.pb.dart';
import 'package:appflowy_backend/protobuf/flowy-user/protobuf.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:fixnum/fixnum.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

/// Firebase Authentication service for offline-first AppFlowy.
///
/// Uses a local loopback HTTP server + Firebase JS SDK in the system browser
/// for Google Sign-In on desktop (avoiding Android Studio / native plugin
/// dependencies on Linux) and Firebase Auth REST APIs for Email/Password.
///
/// Persists the active session to `<storage_path>/firebase_session.json` so
/// the Rust background sync engine can push/pull CRDT updates to Firestore
/// every few seconds while keeping all notes offline-first in RocksDB/SQLite.
class FirebaseAuthService implements AuthService {
  FirebaseAuthService();

  final BackendAuthService _localBackendAuth = BackendAuthService(
    AuthTypePB.Local,
  );

  static const String _sessionFileName = 'firebase_session.json';

  Future<File> _sessionFile() async {
    final dir = await appFlowyApplicationDataDirectory();
    return File(p.join(dir.path, _sessionFileName));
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

  Future<Map<String, dynamic>> _postJson(
    Uri uri,
    Map<String, dynamic> body,
  ) async {
    final client = HttpClient();
    try {
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close();
      final text = await utf8.decoder.bind(res).join();
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final msg =
            (decoded['error']?['message'] as String?) ?? 'Firebase Auth error';
        throw HttpException(msg, uri: uri);
      }
      return decoded;
    } finally {
      client.close(force: true);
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

  @override
  Future<FlowyResult<UserProfilePB, FlowyError>> signUpWithOAuth({
    required String platform,
    Map<String, String> params = const {},
  }) async {
    HttpServer? server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = server.port;
      final completer = Completer<Map<String, dynamic>>();

      server.listen((HttpRequest request) async {
        try {
          if (request.method == 'GET' && request.uri.path == '/') {
            request.response.headers.contentType = ContentType.html;
            request.response.write(_googleSignInHtml(port));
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
    } catch (e) {
      return FlowyResult.failure(_authError('Google Sign-In failed: $e'));
    } finally {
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
      final uri = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${FirebaseConfig.apiKey}',
      );
      Map<String, dynamic> data;
      try {
        data = await _postJson(uri, {
          'email': email,
          'password': password,
          'returnSecureToken': true,
        });
      } on HttpException catch (e) {
        if (e.message.contains('EMAIL_NOT_FOUND')) {
          final signUpUri = Uri.parse(
            'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${FirebaseConfig.apiKey}',
          );
          data = await _postJson(signUpUri, {
            'email': email,
            'password': password,
            'returnSecureToken': true,
          });
        } else {
          rethrow;
        }
      }

      final uid = data['localId'] as String;
      final idToken = data['idToken'] as String;
      final refreshToken = data['refreshToken'] as String;
      final expiresIn = int.tryParse('${data['expiresIn'] ?? 3600}') ?? 3600;
      final displayName = data['displayName'] as String?;

      await _saveSession(
        uid: uid,
        idToken: idToken,
        refreshToken: refreshToken,
        expiresInSeconds: expiresIn,
        email: email,
        displayName: displayName,
      );

      await _ensureLocalWorkspaceUser(
        displayName: displayName,
        email: email,
      );

      final response = GotrueTokenResponsePB.create()
        ..accessToken = idToken
        ..refreshToken = refreshToken
        ..tokenType = 'bearer'
        ..expiresIn = Int64(expiresIn);
      return FlowyResult.success(response);
    } catch (e) {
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
      final uri = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${FirebaseConfig.apiKey}',
      );
      final data = await _postJson(uri, {
        'email': email,
        'password': password,
        'returnSecureToken': true,
      });

      final uid = data['localId'] as String;
      final idToken = data['idToken'] as String;
      final refreshToken = data['refreshToken'] as String;
      final expiresIn = int.tryParse('${data['expiresIn'] ?? 3600}') ?? 3600;

      await _saveSession(
        uid: uid,
        idToken: idToken,
        refreshToken: refreshToken,
        expiresInSeconds: expiresIn,
        email: email,
        displayName: name,
      );

      return _ensureLocalWorkspaceUser(
        displayName: name,
        email: email,
      );
    } catch (e) {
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

  @override
  Future<FlowyResult<void, FlowyError>> signInWithMagicLink({
    required String email,
    Map<String, String> params = const {},
  }) async {
    return FlowyResult.failure(
      _authError('Magic link is not enabled; use Google or Email/Password.'),
    );
  }

  @override
  Future<FlowyResult<GotrueTokenResponsePB, FlowyError>> signInWithPasscode({
    required String email,
    required String passcode,
  }) async {
    return FlowyResult.failure(
      _authError('Passcode is not enabled; use Google or Email/Password.'),
    );
  }

  @override
  Future<void> signOut() async {
    await _clearSession();
    await _localBackendAuth.signOut();
  }

  @override
  Future<FlowyResult<UserProfilePB, FlowyError>> getUser() async {
    return UserBackendService.getCurrentUserProfile();
  }

  String _googleSignInHtml(int port) {
    return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Notely — Sign in with Google</title>
  <style>
    body { font-family: system-ui, sans-serif; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; padding: 16px; box-sizing: border-box; background: #111827; color: #f9fafb; }
    .card { background: #1f2937; padding: 32px; border-radius: 12px; text-align: center; max-width: 400px; width: 100%; box-shadow: 0 10px 25px rgba(0,0,0,.4); }
    button { background: #4f46e5; color: white; border: none; padding: 12px 20px; border-radius: 8px; font-size: 15px; cursor: pointer; margin-top: 16px; }
    button:hover { background: #4338ca; }
    #status { color: #9ca3af; margin-top: 12px; font-size: 14px; }
  </style>
  <script src="https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js"></script>
  <script src="https://www.gstatic.com/firebasejs/10.14.1/firebase-auth-compat.js"></script>
</head>
<body>
  <div class="card">
    <h2>Sign in to Notely</h2>
    <p id="status">Opening Google Sign-In...</p>
    <button id="btn" onclick="startSignIn(true)">Continue with Google</button>
  </div>
  <script>
    firebase.initializeApp({
      apiKey: "${FirebaseConfig.apiKey}",
      authDomain: "${FirebaseConfig.authDomain}",
      projectId: "${FirebaseConfig.projectId}",
      appId: "${FirebaseConfig.appId}"
    });

    const isMobile = /Android|iPhone|iPad|iPod|Mobi/i.test(navigator.userAgent);

    async function sendUserToApp(user) {
      const status = document.getElementById('status');
      status.textContent = 'Completing sign-in...';
      const idToken = await user.getIdToken();
      const resp = await fetch('http://localhost:$port/callback', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          uid: user.uid,
          idToken: idToken,
          refreshToken: user.refreshToken,
          email: user.email,
          displayName: user.displayName,
          photoUrl: user.photoURL
        })
      });
      if (!resp.ok) {
        throw new Error('Callback failed with status ' + resp.status);
      }
      status.textContent = 'Signed in! You can close this tab and return to Notely.';
      document.getElementById('btn').style.display = 'none';
    }

    async function handleLoad() {
      const status = document.getElementById('status');
      try {
        const redirectResult = await firebase.auth().getRedirectResult();
        if (redirectResult && redirectResult.user) {
          sessionStorage.removeItem('notely_redirect_started');
          await sendUserToApp(redirectResult.user);
          return;
        }
        const currentUser = firebase.auth().currentUser;
        if (currentUser) {
          sessionStorage.removeItem('notely_redirect_started');
          await sendUserToApp(currentUser);
          return;
        }
        if (sessionStorage.getItem('notely_redirect_started') === '1') {
          sessionStorage.removeItem('notely_redirect_started');
          status.textContent = 'Tap the button below to finish signing in.';
          return;
        }
      } catch (err) {
        sessionStorage.removeItem('notely_redirect_started');
        status.textContent = 'Sign-in error: ' + (err.message || err);
        return;
      }
      await startSignIn(false);
    }

    async function startSignIn(manualClick) {
      const status = document.getElementById('status');
      try {
        status.textContent = 'Waiting for Google authentication...';
        const provider = new firebase.auth.GoogleAuthProvider();
        if (isMobile) {
          sessionStorage.setItem('notely_redirect_started', '1');
          await firebase.auth().signInWithRedirect(provider);
          return;
        }
        const result = await firebase.auth().signInWithPopup(provider);
        await sendUserToApp(result.user);
      } catch (err) {
        if (!manualClick && (err.code === 'auth/popup-blocked' || err.code === 'auth/operation-not-supported-in-this-environment')) {
          sessionStorage.setItem('notely_redirect_started', '1');
          await firebase.auth().signInWithRedirect(new firebase.auth.GoogleAuthProvider());
          return;
        }
        status.textContent = 'Click the button below if popup was blocked: ' + (err.message || err);
      }
    }

    window.addEventListener('load', handleLoad);
  </script>
</body>
</html>''';
  }
}
