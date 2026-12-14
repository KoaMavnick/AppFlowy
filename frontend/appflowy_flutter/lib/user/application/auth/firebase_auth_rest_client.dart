import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:appflowy/user/application/auth/firebase_config.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

enum AuthFailureKind {
  cancelled,
  network,
  developerConfig,
  invalidCredentials,
  emailExists,
  requiresRecentLogin,
  notSignedIn,
  unsupported,
  unknown,
}

class NotelyAuthException implements Exception {
  const NotelyAuthException({
    required this.kind,
    required this.message,
    this.rawCode,
  });

  final AuthFailureKind kind;
  final String message;
  final String? rawCode;

  @override
  String toString() => message;
}

class FirebaseTokenBundle {
  const FirebaseTokenBundle({
    required this.uid,
    required this.idToken,
    required this.refreshToken,
    required this.expiresInSeconds,
    this.email,
    this.displayName,
    this.emailVerified = false,
  });

  factory FirebaseTokenBundle.fromIdentityToolkitJson(
    Map<String, dynamic> json,
  ) {
    return FirebaseTokenBundle(
      uid: (json['localId'] ?? '').toString(),
      idToken: (json['idToken'] ?? '').toString(),
      refreshToken: (json['refreshToken'] ?? '').toString(),
      expiresInSeconds: int.tryParse('${json['expiresIn'] ?? 3600}') ?? 3600,
      email: json['email'] as String?,
      displayName: json['displayName'] as String?,
      emailVerified: json['emailVerified'] as bool? ?? false,
    );
  }

  final String uid;
  final String idToken;
  final String refreshToken;
  final int expiresInSeconds;
  final String? email;
  final String? displayName;
  final bool emailVerified;
}

class FirebaseAccountInfo {
  const FirebaseAccountInfo({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.emailVerified,
    required this.providerIds,
  });

  factory FirebaseAccountInfo.fromUserJson(Map<String, dynamic> user) {
    final providersRaw = user['providerUserInfo'] as List<dynamic>? ?? const [];
    final providers = <String>[];
    for (final p in providersRaw) {
      if (p is Map<String, dynamic>) {
        final id = (p['providerId'] ?? '').toString();
        if (id.isNotEmpty && !providers.contains(id)) {
          providers.add(id);
        }
      }
    }
    return FirebaseAccountInfo(
      uid: (user['localId'] ?? '').toString(),
      email: (user['email'] ?? '').toString(),
      displayName: (user['displayName'] ?? '').toString(),
      emailVerified: user['emailVerified'] as bool? ?? false,
      providerIds: providers,
    );
  }

  final String uid;
  final String email;
  final String displayName;
  final bool emailVerified;
  final List<String> providerIds;

  bool get hasGoogle => providerIds.contains('google.com');
  bool get hasPassword => providerIds.contains('password');
  bool get canUnlinkAnyProvider => providerIds.length > 1;
}

/// Pure-Dart Firebase Identity Toolkit REST client with explicit 15-second timeouts
/// and deterministic error mapping for both Linux Desktop and Android.
class FirebaseAuthRestClient {
  FirebaseAuthRestClient({
    http.Client? httpClient,
    Duration? timeout,
    String? apiKey,
    String? authDomain,
  })  : _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        _timeout = timeout ?? const Duration(seconds: 15),
        _apiKey = apiKey ?? FirebaseConfig.apiKey,
        _authDomain = authDomain ?? FirebaseConfig.authDomain;

  final http.Client _client;
  final bool _ownsClient;
  final Duration _timeout;
  final String _apiKey;
  final String _authDomain;

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  Uri _toolkitUri(String path) => Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/$path?key=$_apiKey',
      );

  Future<Map<String, dynamic>> _post(
    Uri uri,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(_timeout);

      final decoded = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body) as Map<String, dynamic>;

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final rawError = (decoded['error']?['message'] ??
                'HTTP ${response.statusCode}')
            .toString();
        throw mapFirebaseErrorCode(rawError);
      }
      return decoded;
    } on NotelyAuthException {
      rethrow;
    } on TimeoutException {
      throw const NotelyAuthException(
        kind: AuthFailureKind.network,
        message:
            'Authentication request timed out after 15 seconds. Check your internet connection and try again.',
        rawCode: 'TIMEOUT',
      );
    } on SocketException catch (e) {
      throw NotelyAuthException(
        kind: AuthFailureKind.network,
        message: 'Network error while contacting Firebase Auth: ${e.message}',
        rawCode: 'NETWORK_ERROR',
      );
    } on http.ClientException catch (e) {
      throw NotelyAuthException(
        kind: AuthFailureKind.network,
        message: 'Network connection error: ${e.message}',
        rawCode: 'CLIENT_EXCEPTION',
      );
    } catch (e) {
      throw NotelyAuthException(
        kind: AuthFailureKind.unknown,
        message: 'Unexpected authentication error: $e',
      );
    }
  }

  Future<FirebaseTokenBundle> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final data = await _post(_toolkitUri('accounts:signInWithPassword'), {
      'email': email.trim(),
      'password': password,
      'returnSecureToken': true,
    });
    return FirebaseTokenBundle.fromIdentityToolkitJson(data);
  }

  Future<FirebaseTokenBundle> signUpWithEmailPassword({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final data = await _post(_toolkitUri('accounts:signUp'), {
      'email': email.trim(),
      'password': password,
      'returnSecureToken': true,
    });
    var bundle = FirebaseTokenBundle.fromIdentityToolkitJson(data);
    if (displayName != null && displayName.trim().isNotEmpty) {
      await _post(_toolkitUri('accounts:update'), {
        'idToken': bundle.idToken,
        'displayName': displayName.trim(),
        'returnSecureToken': false,
      });
      bundle = FirebaseTokenBundle(
        uid: bundle.uid,
        idToken: bundle.idToken,
        refreshToken: bundle.refreshToken,
        expiresInSeconds: bundle.expiresInSeconds,
        email: bundle.email,
        displayName: displayName.trim(),
        emailVerified: bundle.emailVerified,
      );
    }
    return bundle;
  }

  Future<FirebaseTokenBundle> signInWithGoogleIdToken({
    required String googleIdToken,
    String? googleAccessToken,
    String? existingIdToken,
  }) async {
    final bodyParts = <String>[
      'id_token=${Uri.encodeQueryComponent(googleIdToken)}',
      if (googleAccessToken != null && googleAccessToken.isNotEmpty)
        'access_token=${Uri.encodeQueryComponent(googleAccessToken)}',
      'providerId=google.com',
    ];
    final payload = <String, dynamic>{
      'postBody': bodyParts.join('&'),
      'requestUri': 'https://$_authDomain',
      'returnIdpCredential': true,
      'returnSecureToken': true,
    };
    if (existingIdToken != null && existingIdToken.isNotEmpty) {
      payload['idToken'] = existingIdToken;
    }
    final data = await _post(_toolkitUri('accounts:signInWithIdp'), payload);
    return FirebaseTokenBundle.fromIdentityToolkitJson(data);
  }

  Future<FirebaseTokenBundle> refreshIdToken(String refreshToken) async {
    final data = await _post(
      Uri.parse('https://securetoken.googleapis.com/v1/token?key=$_apiKey'),
      {
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
      },
    );
    return FirebaseTokenBundle(
      uid: (data['user_id'] ?? '').toString(),
      idToken: (data['id_token'] ?? '').toString(),
      refreshToken: (data['refresh_token'] ?? refreshToken).toString(),
      expiresInSeconds: int.tryParse('${data['expires_in'] ?? 3600}') ?? 3600,
    );
  }

  Future<FirebaseAccountInfo> lookupAccount(String idToken) async {
    final data = await _post(_toolkitUri('accounts:lookup'), {
      'idToken': idToken,
    });
    final users = (data['users'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    if (users.isEmpty) {
      throw const NotelyAuthException(
        kind: AuthFailureKind.notSignedIn,
        message: 'No active Firebase user found for current session.',
      );
    }
    return FirebaseAccountInfo.fromUserJson(users.first);
  }

  Future<void> sendEmailVerification(String idToken) async {
    await _post(_toolkitUri('accounts:sendOobCode'), {
      'requestType': 'VERIFY_EMAIL',
      'idToken': idToken,
    });
  }

  Future<void> sendPasswordResetEmail(String email) async {
    await _post(_toolkitUri('accounts:sendOobCode'), {
      'requestType': 'PASSWORD_RESET',
      'email': email.trim(),
    });
  }

  Future<void> sendSignInLinkToEmail({
    required String email,
    String? continueUrl,
  }) async {
    await _post(_toolkitUri('accounts:sendOobCode'), {
      'requestType': 'EMAIL_SIGNIN',
      'email': email.trim(),
      'continueUrl': continueUrl ?? 'https://$_authDomain/__/auth/action',
      'canHandleCodeInApp': true,
      'androidPackageName': 'io.notely.app',
      'androidInstallApp': true,
    });
  }

  Future<FirebaseTokenBundle> signInWithEmailLink({
    required String email,
    required String oobCode,
  }) async {
    final data = await _post(_toolkitUri('accounts:signInWithEmailLink'), {
      'email': email.trim(),
      'oobCode': oobCode.trim(),
    });
    return FirebaseTokenBundle.fromIdentityToolkitJson(data);
  }

  Future<FirebaseTokenBundle> linkEmailPassword({
    required String idToken,
    required String email,
    required String password,
  }) async {
    final data = await _post(_toolkitUri('accounts:update'), {
      'idToken': idToken,
      'email': email.trim(),
      'password': password,
      'returnSecureToken': true,
    });
    return FirebaseTokenBundle.fromIdentityToolkitJson(data);
  }

  Future<FirebaseAccountInfo> unlinkProvider({
    required String idToken,
    required String providerId,
  }) async {
    final current = await lookupAccount(idToken);
    if (current.providerIds.length <= 1) {
      throw const NotelyAuthException(
        kind: AuthFailureKind.unsupported,
        message:
            'You cannot unlink your last remaining sign-in method. Link another method first.',
        rawCode: 'LAST_PROVIDER_PROTECTED',
      );
    }
    await _post(_toolkitUri('accounts:update'), {
      'idToken': idToken,
      'deleteProvider': [providerId],
    });
    return lookupAccount(idToken);
  }

  Future<FirebaseTokenBundle> changeEmail({
    required String idToken,
    required String newEmail,
  }) async {
    final data = await _post(_toolkitUri('accounts:update'), {
      'idToken': idToken,
      'email': newEmail.trim(),
      'returnSecureToken': true,
    });
    return FirebaseTokenBundle.fromIdentityToolkitJson(data);
  }

  Future<FirebaseTokenBundle> changePassword({
    required String idToken,
    required String newPassword,
  }) async {
    final data = await _post(_toolkitUri('accounts:update'), {
      'idToken': idToken,
      'password': newPassword,
      'returnSecureToken': true,
    });
    return FirebaseTokenBundle.fromIdentityToolkitJson(data);
  }

  Future<void> deleteAccount(String idToken) async {
    await _post(_toolkitUri('accounts:delete'), {
      'idToken': idToken,
    });
  }

  static NotelyAuthException mapFirebaseErrorCode(String rawMessage) {
    final code = rawMessage.split(':').first.trim().toUpperCase();
    switch (code) {
      case 'EMAIL_NOT_FOUND':
      case 'INVALID_PASSWORD':
      case 'INVALID_LOGIN_CREDENTIALS':
        return NotelyAuthException(
          kind: AuthFailureKind.invalidCredentials,
          message: 'Incorrect email or password. Please check your credentials.',
          rawCode: code,
        );
      case 'INVALID_EMAIL':
        return NotelyAuthException(
          kind: AuthFailureKind.invalidCredentials,
          message: 'Please enter a valid email address.',
          rawCode: code,
        );
      case 'WEAK_PASSWORD':
        return NotelyAuthException(
          kind: AuthFailureKind.invalidCredentials,
          message: 'Password is too weak. Use at least 6 characters.',
          rawCode: code,
        );
      case 'EMAIL_EXISTS':
      case 'CREDENTIAL_ALREADY_IN_USE':
        return NotelyAuthException(
          kind: AuthFailureKind.emailExists,
          message:
              'An account with this email or credential already exists.',
          rawCode: code,
        );
      case 'CREDENTIAL_TOO_OLD_LOGIN_AGAIN':
      case 'TOKEN_EXPIRED':
      case 'INVALID_ID_TOKEN':
        return NotelyAuthException(
          kind: AuthFailureKind.requiresRecentLogin,
          message: 'For security, please re-authenticate before continuing.',
          rawCode: code,
        );
      case 'OPERATION_NOT_ALLOWED':
        return NotelyAuthException(
          kind: AuthFailureKind.developerConfig,
          message:
              'This sign-in provider is not enabled in Firebase Authentication Console.',
          rawCode: code,
        );
      case 'TOO_MANY_ATTEMPTS_TRY_LATER':
        return NotelyAuthException(
          kind: AuthFailureKind.unknown,
          message: 'Too many attempts. Please wait a moment and try again.',
          rawCode: code,
        );
      case 'USER_DISABLED':
        return NotelyAuthException(
          kind: AuthFailureKind.invalidCredentials,
          message: 'This account has been disabled.',
          rawCode: code,
        );
      case 'INVALID_OOB_CODE':
      case 'EXPIRED_OOB_CODE':
        return NotelyAuthException(
          kind: AuthFailureKind.invalidCredentials,
          message: 'The sign-in or verification link is invalid or expired.',
          rawCode: code,
        );
      default:
        return NotelyAuthException(
          kind: AuthFailureKind.unknown,
          message: rawMessage,
          rawCode: code,
        );
    }
  }

  /// Classifies native Android Google Sign-In exceptions (`PlatformException`,
  /// `TimeoutException`, `ApiException: 10` / `12500` / `7` / `12501`, etc.)
  /// into distinct user-friendly error categories.
  static NotelyAuthException classifyGoogleSignInException(Object error) {
    if (error is NotelyAuthException) return error;
    if (error is TimeoutException) {
      return const NotelyAuthException(
        kind: AuthFailureKind.network,
        message:
            'Google Sign-In timed out after 15 seconds. Check your internet connection and Google Play Services.',
        rawCode: 'TIMEOUT',
      );
    }
    if (error is SocketException) {
      return NotelyAuthException(
        kind: AuthFailureKind.network,
        message: 'No internet connection during Google Sign-In: ${error.message}',
        rawCode: 'NETWORK_ERROR',
      );
    }
    if (error is PlatformException) {
      final code = error.code.toLowerCase();
      final msg = '${error.message ?? ''} ${error.details ?? ''}'.trim();
      final upper = msg.toUpperCase();
      if (code == 'sign_in_canceled' ||
          upper.contains('12501') ||
          upper.contains('CANCELED') ||
          upper.contains('CANCELLED')) {
        return const NotelyAuthException(
          kind: AuthFailureKind.cancelled,
          message: 'Google Sign-In was cancelled.',
          rawCode: 'SIGN_IN_CANCELED',
        );
      }
      if (code == 'network_error' || upper.contains('APIEXCEPTION: 7')) {
        return NotelyAuthException(
          kind: AuthFailureKind.network,
          message:
              'Network error during Google Sign-In. Check connectivity and retry.',
          rawCode: error.code,
        );
      }
      if (code == 'sign_in_failed' ||
          upper.contains('APIEXCEPTION: 10') ||
          upper.contains('APIEXCEPTION: 12500') ||
          upper.contains('DEVELOPER_ERROR') ||
          upper.contains('SIGN_IN_FAILED')) {
        return NotelyAuthException(
          kind: AuthFailureKind.developerConfig,
          message:
              'Android Google Sign-In configuration error (${msg.isEmpty ? error.code : msg}). Ensure Firebase has package `io.notely.app`, your APK SHA-1/SHA-256 fingerprint, Web client ID (`serverClientId`), and a current `google-services.json`.',
          rawCode: error.code,
        );
      }
      return NotelyAuthException(
        kind: AuthFailureKind.unknown,
        message:
            'Google Sign-In failed (${error.code}): ${msg.isEmpty ? "unknown error" : msg}',
        rawCode: error.code,
      );
    }
    final text = error.toString();
    if (text.contains('12501') || text.toLowerCase().contains('cancel')) {
      return const NotelyAuthException(
        kind: AuthFailureKind.cancelled,
        message: 'Google Sign-In was cancelled.',
        rawCode: 'CANCELED',
      );
    }
    if (text.contains('ApiException: 10') ||
        text.contains('ApiException: 12500') ||
        text.contains('DEVELOPER_ERROR')) {
      return NotelyAuthException(
        kind: AuthFailureKind.developerConfig,
        message:
            'Android Google Sign-In configuration error ($text). Check SHA-1/SHA-256 and Web client ID in Firebase.',
        rawCode: 'DEVELOPER_ERROR',
      );
    }
    return NotelyAuthException(
      kind: AuthFailureKind.unknown,
      message: 'Google Sign-In failed: $text',
    );
  }
}
