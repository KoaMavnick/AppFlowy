# Notely – GitHub Builds & Releases

How Notely (this fork of AppFlowy) is built, released and updated, plus the problems we hit and how they were fixed.

## Downloads

Always the latest build: <https://github.com/KoaMavnick/AppFlowy/releases/tag/notely-latest>

| Platform | File | Install |
|---|---|---|
| Linux (any distro) | `Notely-x86_64.AppImage` | `chmod +x Notely-x86_64.AppImage && ./Notely-x86_64.AppImage` |
| Debian / Ubuntu / Parrot | `Notely-linux-x86_64.deb` | `sudo apt install ./Notely-linux-x86_64.deb` |
| Linux (no root) | `Notely-linux-x86_64.tar.gz` | extract, then run `./install.sh` (adds Notely to your app launcher) |
| Android (arm64) | `Notely-android-release.apk` | open the APK, allow "install unknown apps" once |

> If you have the old stock AppFlowy `.deb` installed, remove it first (`sudo apt remove appflowy`). The Notely `.deb` replaces it.

## The workflow

File: [`.github/workflows/build_notely.yml`](.github/workflows/build_notely.yml)

It runs on every push to `main`, or manually (**Actions → Build Notely (Linux & Android) → Run workflow**).

| Job | What it does | Output |
|---|---|---|
| `build-linux` | Builds the Rust core + Flutter Linux bundle, then runs `frontend/scripts/linux_distribution/notely/build_notely_packages.sh` | AppImage, `.deb`, `.tar.gz` |
| `build-android` | Cross-compiles the Rust core for `aarch64-linux-android`, then `flutter build apk --release` | `Notely-android-release.apk` |
| `publish-release` | Publishes whatever succeeded to the `notely-latest` release | release assets |

`publish-release` runs even if one platform fails, so a broken Android build never blocks the Linux release.

### Tech stack pinned for Android

| Component | Version |
|---|---|
| Flutter | 3.27.4 |
| Rust | 1.85.0 (+ `stable`, needed by Cargokit) |
| JDK | 17 |
| Gradle / AGP | 8.1 / 8.1.0 |
| Kotlin | 1.9.24 |
| Android NDK / compileSdk | 24.0.8215888 / 35 |
| ABI | arm64-v8a only |

## Auto-updates

Notely checks the `notely-latest` release on startup (`lib/shared/notely_updater.dart`):

- **Linux AppImage:** downloads the new AppImage over the running one, then offers "Restart Now".
- **Linux tar.gz install:** extracts the new bundle over the install folder, then offers "Restart Now".
- **Linux `.deb`:** installs to a root-owned folder, so it cannot self-update. Re-install the new `.deb`.
- **Android:** downloads the new APK and opens Android's install prompt (one tap to confirm).

## Local builds

```bash
cd frontend
cargo make appflowy-flutter-deps-tools
cargo make --profile development-linux-x86_64 appflowy-dev
cd appflowy_flutter && flutter run -d linux
```

Notes for Debian/Parrot with backports enabled: install `-dev` packages with `-t echo-backports`, otherwise `apt` reports unmet dependencies. Cap Rust parallelism on low-RAM machines with `CARGO_BUILD_JOBS=1`.

## Troubleshooting history (so we don't repeat it)

| Symptom | Cause | Fix |
|---|---|---|
| `rustup: not found` in `cargo make` | Rust installed from `apt` without rustup | Install rustup with toolchain 1.85.0 |
| Window opens but is stock AppFlowy | Old November `.deb` still installed | Remove it; install the Notely package |
| `init_sdk` panic on launch | Dart passed authenticator type `5` (Firebase) to Rust, which only knows `0`/`2` | `rust_sdk.dart` passes `0` (local) when Firebase is active |
| Android: `mergeReleaseJniLibFolders` "Duplicate resources" | `libdart_ffi.so` copied into both `src/main/jniLibs` and `app/jniLibs` | Keep only `src/main/jniLibs/arm64-v8a` |
| Android: `compileReleaseKotlin` `InvocationTargetException` (`desktop_drop`, `device_info_plus`) | Plugins pinned to Kotlin 1.7.x / AGP 7.x clashing with root Kotlin 1.9.24 / AGP 8.1.0; Kotlin compiler also ran inside Gradle's heap | CI rewrites plugin buildscripts to 1.9.24 / 8.1.0; Kotlin runs as its own daemon (`gradle.properties`) |
| Android: Cargokit can't find a Rust toolchain | `super_native_extensions` always calls the `stable` toolchain | CI installs `stable` plus the Android targets |
| Android: runner out of disk | Rust `target/` is very large | `rm -rf rust-lib/target` after copying `libdart_ffi.so` |
| `Commit messages lint` fails on push | `commitlint.config.js` rejects commit headers longer than **100 characters**, body lines longer than **200 characters**, footer lines longer than **100 characters**, or missing a lowercase conventional type (`feat`, `fix`, `docs`, `chore`, `ci`, `build`, `refactor`, `style`, `test`) | Keep subject lines under 100 chars and wrap every commit body line under 200 chars (footer lines under 100 chars). Note: if only `Commit messages lint` fails while `Build Notely (Linux & Android)` passes, `notely-latest` release binaries still publish normally. |
| Can't read GitHub Actions logs without logging in | Job logs/artifacts need auth | On failure the workflow prints a failure summary and uploads `android-build-failure-log` |

## Reading a failed build

1. Open the failed run under **Actions**.
2. Open the failing job, then the step named `Generate protobuf/event bindings & Build Android APK`.
3. Look for the `ANDROID BUILD FAILURE SUMMARY` and `DEEP DIAGNOSTICS` sections near the bottom.
4. The full log is also attached to the run as the `android-build-failure-log` artifact.

## Secrets & security

- The Firebase web `apiKey` in `firebase_config.dart` is a public client identifier. Access is enforced by Firebase Auth and `firestore.rules` (owner-only). Restrict the key to the Identity Toolkit, Token Service and Cloud Firestore APIs in Google Cloud Console.
- Never commit `FIREBASE_TOKEN`, `google-services.json`, `.jks` keystores, `key.properties`, service-account JSON files, or GitHub tokens (all gitignored).
- Optional GitHub Actions secrets decoded automatically by `build_notely.yml` for Android Firebase Google Sign-In & release signing:
  - `GOOGLE_SERVICES_JSON_B64`: base64-encoded `android/app/google-services.json` (must match `applicationId` `io.notely.app` with your keystore SHA-1/SHA-256 and `client_type: 3` Web OAuth client).
  - `NOTELY_GOOGLE_WEB_CLIENT_ID`: fallback `--dart-define=NOTELY_GOOGLE_WEB_CLIENT_ID=...` if building without `google-services.json`.
  - `ANDROID_KEYSTORE_B64` & `ANDROID_KEY_PROPERTIES`: base64-encoded upload/release `.jks` and `key.properties` (otherwise CI signs with the runner debug keystore).
