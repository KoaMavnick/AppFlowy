# Android Google Sign-In Diagnosis (`notely-9b175`)

> Diagnostic audit only — conducted prior to applying any code changes (Part 1, Item 1).

## Observed Symptom
On Android, tapping **"Sign in with Google"** opens the external browser / Custom Tab to `http://localhost:<random_port>/`, which loads slowly, redirects through Firebase Auth (`https://notely-9b175.firebaseapp.com/__/auth/handler`), returns to `http://localhost:<port>/` displaying `"Completing sign-in..."` / `"Waiting for authentication..."`, hangs indefinitely, and never signs the user into the Notely Android app.

## Audit Checklist

### 1. Platform Branching (What the Google Button Does on Android)
- **Sign-in UI (`lib/user/presentation/screens/sign_in_screen/widgets/third_party_sign_in_button/third_party_sign_in_buttons.dart:28-45`):** Both `_DesktopThirdPartySignIn` and `_MobileThirdPartySignIn` dispatch the identical event `SignInEvent.signInWithOAuth(platform: 'google')`.
- **Auth BLoC (`lib/user/application/sign_in_bloc.dart:208-231`):** Calls `authService.signUpWithOAuth(platform: platform)` (`FirebaseAuthService`).
- **Missing Platform Branching (`lib/user/application/auth/firebase_auth_service.dart:143-229`):**
  `FirebaseAuthService.signUpWithOAuth()` has **no `Platform.isAndroid` check**. On Android it executes the exact same desktop workaround:
  1. Binds a loopback server (`HttpServer.bind(InternetAddress.loopbackIPv4, 0)` at line 150).
  2. Launches `http://localhost:$port/` in an external browser (`afLaunchUri(authUri, mode: LaunchMode.externalApplication)` at line 182).
  3. Serves `_googleSignInHtml(port)` (`lines 374-484`), which detects mobile user agents (`lines 405, 463-466`) and invokes web `firebase.auth().signInWithRedirect(provider)`.
  4. Attempts `fetch('http://localhost:$port/callback', { method: 'POST', ... })` (`line 411`) after redirect completion.
- Why this fails fundamentally on Android:
  - Android aggressively backgrounds/suspends or kills the Flutter Activity's ephemeral localhost socket when switching to Chrome / Custom Tabs (`launchMode="singleInstance"` in `AndroidManifest.xml:6`).
  - Modern Android Chrome / Custom Tabs enforce third-party cookie / Storage Partitioning (`chrome://flags` Privacy Sandbox), breaking Firebase Web SDK's `signInWithRedirect` cross-origin session recovery on an insecure `http://localhost` origin, or blocking mixed-origin POSTs back to `http://localhost` (`Completing sign-in...` hangs or `fetch` fails silently / waits).
  - The browser tab does not deep-link back into the Android app (`MainActivity.kt` has no callback return and `AndroidManifest.xml:36-38` declares broad `http`/`https` and `appflowy-flutter` schemes).

### 2. `applicationId` / `namespace` vs `google-services.json` `package_name`
- `frontend/appflowy_flutter/android/app/build.gradle`:
  - `applicationId "io.notely.app"` (line 54 — updated during Notely rebrand)
  - `namespace 'io.appflowy.appflowy'` (line 90 — still upstream AppFlowy namespace)
- `frontend/appflowy_flutter/android/app/src/main/kotlin/com/example/app_flowy/MainActivity.kt` (and `NotelyWidgetProvider.kt`, `NotelyReminderReceiver.kt`):
  - Declared as `package io.appflowy.appflowy`, residing under directory `kotlin/com/example/app_flowy/`.
- **`android/app/google-services.json`**: **DOES NOT EXIST** in the repository at all!
  - Even if it existed earlier, `applicationId` is now `"io.notely.app"`, so any Firebase Android app registered under an older ID (e.g. `io.appflowy.appflowy` or `com.example.app_flowy`) would mismatch `"io.notely.app"` unless explicitly registered for `io.notely.app` in Firebase Console.

### 3. `google-services.json` & Google Services Gradle Plugin Status
- `frontend/appflowy_flutter/android/app/google-services.json`: **Missing**.
- `frontend/appflowy_flutter/android/build.gradle` (`lines 8-11`): Does **not** declare `classpath 'com.google.gms:google-services:4.4.2'` (or equivalent).
- `frontend/appflowy_flutter/android/app/build.gradle` (`lines 24-26`): Does **not** apply `com.google.gms.google-services`.
- Consequently, Android builds never generate Firebase resources (`default_web_client_id`, `google_app_id`, `google_api_key`, `firebase_database_url`, `gcm_defaultSenderId`).

### 4. Keystore Fingerprints (Debug & Release)
- **`android/app/key.properties`**: Does **not** exist in the repo.
- `android/app/build.gradle` (`lines 67-83`):
  - `signingConfigs.release` reads `key.properties` only if present, **and `buildTypes.release` line 79 hardcodes `signingConfig signingConfigs.debug`** (`// signingConfig signingConfigs.release` commented out on line 78).
- **Local Keystore Inspection (`keytool` / `./gradlew signingReport`):**
  - Neither `~/.android/debug.keystore` nor the Android SDK / `gradlew` binary exists on this headless Linux build host (`ls /home/koamavnick/.android/` returned "No such file or directory").
  - Therefore `./gradlew signingReport` could not be executed locally. On GitHub Actions (`ubuntu-22.04` in `.github/workflows/build_notely.yml`), Flutter/Gradle auto-generates an ephemeral `~/.android/debug.keystore` per runner job!
  - **CRITICAL CONSEQUENCE FOR ANDROID SIGN-IN:** Because CI currently signs **release APKs** with each ephemeral runner's auto-generated `debug.keystore` (`signingConfigs.debug`), **every CI run produces a different SHA-1 certificate fingerprint** unless a deterministic upload/release keystore (via encrypted CI secret) or a committed/cached debug keystore fingerprint is registered in Firebase! Google Sign-In (`ApiException: 10` / DEVELOPER_ERROR) strictly rejects any APK whose signing certificate SHA-1 is not registered for `io.notely.app` in Firebase Project Settings.
  - Note: If distributing via Google Play in the future, Google Play App Signing introduces a separate App Signing key certificate SHA-1/SHA-256 (found in Play Console -> Release -> Setup -> App integrity) that must also be added alongside the upload/debug SHA-1s.

### 5. Web OAuth Client (`client_type: 3`) & `serverClientId`
- Because `google-services.json` is absent and `firebase_auth` / `google_sign_in` plugins are not yet installed, no Android OAuth Web client (`client_type: 3`) or `serverClientId` is passed in Dart (`firebase_config.dart` only contains Web SDK fields: `projectId = 'notely-9b175'`, `appId = '1:681632745364:web:e40e18a4106cf2da6a7181'`, `apiKey`, `authDomain`, `storageBucket`, `messagingSenderId = '681632745364'`, `measurementId`).
- Native Android Google Sign-In (`google_sign_in` -> Firebase `GoogleAuthProvider.credential(idToken: ..., accessToken: ...)`) **requires** the OAuth 2.0 Web Client ID (`xxxx-xxxx.apps.googleusercontent.com`, listed as `"client_type": 3` inside `google-services.json` and generated as `R.string.default_web_client_id`) as `serverClientId` to mint an OIDC `idToken` accepted by Firebase Auth.

### 6. Flutter Plugins, `minSdk`, Permissions, Network & R8 Config
- **`pubspec.yaml`:** `firebase_core`, `firebase_auth`, and `google_sign_in` are **NOT listed** (`lines 11-153`).
- **`android/app/build.gradle`:** `compileSdkVersion 35`, `targetSdkVersion 35`, `minSdkVersion 29` (`lines 35, 55-56`), `multiDexEnabled true` (`line 59`), `JavaVersion.VERSION_17` (`lines 39-40`), Kotlin `1.9.24`, AGP `8.1.0`. Compatible with modern `firebase_core` (^3.x) + `firebase_auth` (^5.x) + `google_sign_in` (^6.x) or Credential Manager.
- **`AndroidManifest.xml`:**
  - `INTERNET` and `ACCESS_NETWORK_STATE` are present (`lines 69-70`).
  - `android:networkSecurityConfig` is not overridden (default Android 9+ blocks unencrypted cleartext HTTP except `localhost` — yet another fragility of using an `http://localhost` web server on Android).
  - R8/ProGuard: `minifyEnabled false`, `shrinkResources false` (`build.gradle:80-81`), so R8 is currently not stripping classes.
- **`AndroidManifest.xml:32-39`:** Intent filter lists `<data android:scheme="http" />` and `<data android:scheme="https" />` generically alongside `appflowy-flutter`, which should be narrowed so Notely doesn't intercept arbitrary `http`/`https` browser URLs during OAuth flows.

### 7. Why It Is Slow / Hangs
1. **No platform guard**: Android executes desktop loopback (`firebase_auth_service.dart:150-194`).
2. **External CDN dependency**: `_googleSignInHtml` loads two `gstatic.com` Firebase JS compat bundles over the mobile network inside Chrome (`lines 388-389`), then runs full Google account redirect + Firebase Auth handler redirect (`notely-9b175.firebaseapp.com/__/auth/handler`).
3. **5-minute wait with no UI timeout**: `await completer.future.timeout(const Duration(minutes: 5))` (`line 193`) blocks the loading spinner for **up to 300 seconds** when the Chrome Custom Tab never finishes POSTing to `http://localhost:$port/callback` or the background socket dies while the app was backgrounded.
4. **No HTTP client timeout**: `_postJson()` (`firebase_auth_service.dart:78-99`) creates `HttpClient()` with no `connectionTimeout` or request `.timeout(...)`.

### 8. Where Errors Are Swallowed / Opaque
- **`SignInScreen._showSignInError` (`lib/user/presentation/screens/sign_in_screen/sign_in_screen.dart:31-42`):** Only logs `Log.error('Sign in error: $error')`! For OAuth (`signUpWithOAuth`) failures, **nothing displays the error to the user on the sign-in screen** (`ContinueWithEmailAndPassword` only listens for email field errors; `ThirdPartySignInButtons` has no error banner!).
- **`SignInBloc._stateFromCode` (`lib/user/application/sign_in_bloc.dart:466-508`):** Maps generic `FlowyError` messages, often surfacing raw exceptions or leaving the user without actionable feedback.
- **`_googleSignInHtml` (`firebase_auth_service.dart:450-477`):** JS errors only update text inside the orphaned Chrome tab (`status.textContent = ...`) and never notify the Flutter app's `HttpServer` callback, so Flutter keeps waiting until the 5-minute timeout expires.

---

## ROOT CAUSE SUMMARY
1. **Primary Bug (`lib/user/application/auth/firebase_auth_service.dart:143-229`):** `FirebaseAuthService.signUpWithOAuth()` lacks a desktop-only platform check and unconditionally runs the desktop `http://localhost:$port` loopback + browser `signInWithRedirect` flow on Android, where Android suspends background localhost listeners and Chrome blocks/partitions cross-site redirect storage on `http://localhost`, leaving Flutter waiting up to 5 minutes (`line 193`) with no error UI (`sign_in_screen.dart:38-40`).
2. **Missing Native Android Firebase Setup (`pubspec.yaml`, `android/build.gradle`, `android/app/build.gradle`):** `firebase_core`, `firebase_auth`, and `google_sign_in` are absent; `google-services.json` and the `com.google.gms.google-services` Gradle plugin are missing; `applicationId` is `io.notely.app` while no deterministic keystore SHA-1 or Web OAuth `serverClientId` (`client_type: 3`) is registered for `io.notely.app` in Firebase Console; release CI builds currently sign with an ephemeral `debug.keystore` (`android/app/build.gradle:79`).

## Exact Manual Steps Required in Firebase / Google Cloud Console
1. **Open Firebase Console** for project **`notely-9b175`**.
2. **Add / Verify Android App:**
   - Go to **Project Settings -> General -> Your apps -> Add app -> Android**.
   - Android package name: **`io.notely.app`** (must match `applicationId "io.notely.app"` in `android/app/build.gradle`).
   - Register **SHA-1** and **SHA-256** fingerprints for:
     - Your local debug keystore: run `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android`
     - Your release keystore (and if ever published to Play Store, the Play App Signing certificate SHA-1/SHA-256).
     - *CI Tip:* Generate a persistent upload/release keystore (`.jks`), configure `android/key.properties` via GitHub Actions secrets so CI APKs always have the same SHA-1/SHA-256, and register that SHA-1/SHA-256 in Firebase.
3. **Enable Sign-in Providers:**
   - Go to **Authentication -> Sign-in method** -> ensure **Google** is Enabled (and copy/verify the **Web SDK configuration -> Web client ID**, which matches `client_type: 3` in `google-services.json`).
   - Also enable **Email/Password** (and **Email link (passwordless sign-in)** if desired) for Part 1 Items 5–7.
4. **Download `google-services.json`:**
   - Download the updated `google-services.json` from Firebase Project Settings (confirm it contains `"package_name": "io.notely.app"` and an `"oauth_client"` entry with `"client_type": 3`).
   - Place it at `frontend/appflowy_flutter/android/app/google-services.json` (gitignored!) and/or encode it as GitHub secret `GOOGLE_SERVICES_JSON_B64` for CI builds.
