import 'dart:async';
import 'dart:io';

import 'package:appflowy/user/application/auth/firebase_auth_rest_client.dart';
import 'package:appflowy/user/application/auth/firebase_config.dart';
import 'package:appflowy_backend/log.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

class AndroidGoogleSignInResult {
  const AndroidGoogleSignInResult({
    required this.tokenBundle,
    required this.googleIdToken,
    this.googleAccessToken,
  });

  final FirebaseTokenBundle tokenBundle;
  final String googleIdToken;
  final String? googleAccessToken;
}

/// Native Google Sign-In + FirebaseAuth bridge exclusively for Android.
///
/// Uses Android's `google_sign_in` SDK with Firebase's OAuth 2.0 Web Client ID
/// (`serverClientId`, `client_type: 3`) instead of any localhost loopback web
/// server or external Chrome redirect.
class AndroidNativeGoogleAuth {
  AndroidNativeGoogleAuth({
    FirebaseAuthRestClient? restClient,
  }) : _restClient = restClient ?? FirebaseAuthRestClient();

  static const MethodChannel _authChannel = MethodChannel('io.notely.app/auth');
  static const Duration _timeout = Duration(seconds: 15);

  final FirebaseAuthRestClient _restClient;

  /// Resolves the Web Client ID (`client_type: 3`) required as `serverClientId`.
  Future<String?> resolveWebClientId() async {
    if (FirebaseConfig.webClientId.trim().isNotEmpty) {
      return FirebaseConfig.webClientId.trim();
    }
    if (!Platform.isAndroid) return null;
    try {
      final fromAndroidRes =
          await _authChannel.invokeMethod<String>('getGoogleWebClientId');
      if (fromAndroidRes != null && fromAndroidRes.trim().isNotEmpty) {
        return fromAndroidRes.trim();
      }
    } catch (e) {
      Log.error('[AndroidAuth] Failed reading default_web_client_id: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>> diagnostics() async {
    if (!Platform.isAndroid) {
      return const {'platform': 'non-android'};
    }
    try {
      final status = await _authChannel
          .invokeMapMethod<String, dynamic>('getAndroidFirebaseStatus');
      return status ?? <String, dynamic>{};
    } catch (e) {
      return <String, dynamic>{'error': e.toString()};
    }
  }

  Future<void> _ensureFirebaseInitialized() async {
    if (Firebase.apps.isNotEmpty) return;
    try {
      await Firebase.initializeApp().timeout(_timeout);
      Log.info('[AndroidAuth] Firebase.initializeApp() succeeded via google-services.');
    } catch (e) {
      Log.error('[AndroidAuth] Firebase.initializeApp() failed: $e');
      throw const NotelyAuthException(
        kind: AuthFailureKind.developerConfig,
        message:
            'Firebase is not initialized on Android. Ensure android/app/google-services.json matches package io.notely.app and rebuild.',
        rawCode: 'MISSING_GOOGLE_SERVICES',
      );
    }
  }

  Future<GoogleSignInAuthentication> _obtainGoogleCredential({
    bool forceAccountPicker = false,
  }) async {
    final webClientId = await resolveWebClientId();
    if (webClientId == null || webClientId.isEmpty) {
      Log.error(
        '[AndroidAuth] Missing serverClientId (default_web_client_id).',
      );
      throw const NotelyAuthException(
        kind: AuthFailureKind.developerConfig,
        message:
            'Google Sign-In Web Client ID (client_type 3) is missing. Download android/app/google-services.json from Firebase Console (project notely-9b175, package io.notely.app) and rebuild.',
        rawCode: 'MISSING_WEB_CLIENT_ID',
      );
    }

    final googleSignIn = GoogleSignIn(
      scopes: const ['email', 'profile'],
      serverClientId: webClientId,
    );

    if (forceAccountPicker) {
      try {
        await googleSignIn.signOut().timeout(const Duration(seconds: 5));
      } catch (_) {}
    }

    Log.info('[AndroidAuth] Starting native GoogleSignIn.signIn()');
    final account = await googleSignIn.signIn().timeout(_timeout);
    if (account == null) {
      Log.info('[AndroidAuth] User cancelled native Google Sign-In.');
      throw const NotelyAuthException(
        kind: AuthFailureKind.cancelled,
        message: 'Google Sign-In was cancelled.',
        rawCode: 'SIGN_IN_CANCELED',
      );
    }

    Log.info('[AndroidAuth] Fetching Google OAuth authentication tokens');
    final googleAuth = await account.authentication.timeout(_timeout);
    final idToken = googleAuth.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw const NotelyAuthException(
        kind: AuthFailureKind.developerConfig,
        message:
            'Google returned no ID token. Confirm Web client ID (client_type 3) matches Firebase Authentication in project notely-9b175.',
        rawCode: 'MISSING_GOOGLE_ID_TOKEN',
      );
    }
    return googleAuth;
  }

  /// Performs native Google Sign-In on Android and authenticates Firebase via
  /// `firebase_auth` plus an Identity Toolkit `signInWithIdp` exchange so Rust
  /// CRDT sync receives both `id_token` and `refresh_token`.
  Future<AndroidGoogleSignInResult> signIn({
    bool forceAccountPicker = false,
  }) async {
    if (!Platform.isAndroid) {
      throw const NotelyAuthException(
        kind: AuthFailureKind.unsupported,
        message: 'AndroidNativeGoogleAuth is only supported on Android.',
      );
    }
    try {
      await _ensureFirebaseInitialized();
      final googleAuth = await _obtainGoogleCredential(
        forceAccountPicker: forceAccountPicker,
      );
      final credential = fb_auth.GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      Log.info('[AndroidAuth] Signing into FirebaseAuth with Google credential');
      final userCred = await fb_auth.FirebaseAuth.instance
          .signInWithCredential(credential)
          .timeout(_timeout);
      final fbUser = userCred.user;
      if (fbUser == null) {
        throw const NotelyAuthException(
          kind: AuthFailureKind.unknown,
          message: 'Firebase sign-in returned no user.',
        );
      }
      final nativeIdToken =
          await fbUser.getIdToken().timeout(_timeout) ?? '';

      // Exchange Google ID token via REST too so `refresh_token` is captured for
      // Rust `firebase_session.json` sync loop without altering desktop behavior.
      FirebaseTokenBundle bundle;
      try {
        bundle = await _restClient.signInWithGoogleIdToken(
          googleIdToken: googleAuth.idToken!,
          googleAccessToken: googleAuth.accessToken,
        );
      } catch (e) {
        Log.warn('[AndroidAuth] REST refresh-token exchange fallback: $e');
        bundle = FirebaseTokenBundle(
          uid: fbUser.uid,
          idToken: nativeIdToken,
          refreshToken: '',
          expiresInSeconds: 3600,
          email: fbUser.email,
          displayName: fbUser.displayName,
          emailVerified: fbUser.emailVerified,
        );
      }

      return AndroidGoogleSignInResult(
        tokenBundle: bundle,
        googleIdToken: googleAuth.idToken!,
        googleAccessToken: googleAuth.accessToken,
      );
    } on fb_auth.FirebaseAuthException catch (e) {
      Log.error(
        '[AndroidAuth] FirebaseAuthException (${e.code}): ${e.message}',
      );
      throw FirebaseAuthRestClient.mapFirebaseErrorCode(
        '${e.code}: ${e.message ?? ''}',
      );
    } catch (e) {
      Log.error('[AndroidAuth] Native Google sign-in error: $e');
      throw FirebaseAuthRestClient.classifyGoogleSignInException(e);
    }
  }

  /// Obtains a fresh Google OAuth ID token for linking or re-authentication.
  Future<GoogleSignInAuthentication> obtainFreshGoogleTokenForReauth() async {
    if (!Platform.isAndroid) {
      throw const NotelyAuthException(
        kind: AuthFailureKind.unsupported,
        message: 'Android Google re-auth is Android only.',
      );
    }
    try {
      await _ensureFirebaseInitialized();
      return await _obtainGoogleCredential();
    } catch (e) {
      throw FirebaseAuthRestClient.classifyGoogleSignInException(e);
    }
  }

  Future<void> signOut() async {
    if (!Platform.isAndroid) return;
    try {
      await GoogleSignIn().signOut().timeout(const Duration(seconds: 5));
    } catch (_) {}
    try {
      if (Firebase.apps.isNotEmpty) {
        await fb_auth.FirebaseAuth.instance
            .signOut()
            .timeout(const Duration(seconds: 5));
      }
    } catch (_) {}
  }
}
