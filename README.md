# OpenVPS Console

A small mobile console for [OpenVPS](https://openvps.dev) servers. Sign in with an API key, see your VPS servers, and open an SSH terminal from your phone. Android and iOS, built with Flutter.

<p align="center">
  <img src="https://video-cdn.openvps.dev/videos/console/lock-screen.jpg?v=2" width="230" alt="Lock screen with biometric unlock">
  <img src="https://video-cdn.openvps.dev/videos/console/ssh-connect.jpg?v=2" width="230" alt="SSH connection form">
  <img src="https://video-cdn.openvps.dev/videos/console/terminal.jpg?v=2" width="230" alt="Connected SSH terminal">
</p>

## Features

- **API key sign in.** Paste a key from your OpenVPS profile. The app checks it against the API before saving it.
- **Server list.** Your VPS services with name, IP and status. Services that are not VPS are hidden and never open an SSH screen.
- **SSH terminal.** A real terminal emulator (xterm) with 10,000 lines of scrollback that resizes with the keyboard.
- **Connection details filled in for you.** Address, port and user come from the API for the server you picked, and the password field is filled when the API provides a credential. Every field can be edited, and you can paste a private key (PEM) instead of using a password.
- **Terminal key bar.** Esc, Tab, arrows, Home/End, PgUp/PgDn, Del, a sticky Ctrl, the usual control codes (^C, ^D, ^Z, ...) and Copy/Paste.
- **Optional app lock.** Biometric or device-credential unlock, asked at start and again after 30 seconds in the background.
- **Nothing collected.** No analytics, no ads, no crash reporting.
- Privacy policy and terms link to the pages on openvps.dev.

## How it talks to the API

Base URL `https://api.openvps.dev/v1`, header `Authorization: Bearer <key>`.

| Request | Used for |
| --- | --- |
| `GET /me` | check the key before it is saved |
| `GET /services?limit=100` | the server list |

The key needs these scopes:

- `profile:read`
- `services:read`
- `services:credentials` (only used to pre-fill the connection credential)

Per server the app reads the connection details it needs (address, port, user) and, when the API provides it, the credential used to open the session. The API's field names are not documented, so the app tries the common ones and falls back to showing the raw JSON for that service.

## Build

You need Flutter 3.x (Dart 3.3+), JDK 17 and the Android SDK. For iOS you also need Xcode.

The repo holds the Dart code plus the platform files that differ from a stock `flutter create` project, not the generated scaffolding. Generate that first:

```bash
flutter create . --platforms=android,ios --org dev.openvps --project-name openvps_console
```

Then keep the files from this repo at these paths. Restore them from git if `flutter create` overwrote them.

| File | Why it differs |
| --- | --- |
| `android/app/src/main/AndroidManifest.xml` | INTERNET and USE_BIOMETRIC permissions, app name "OpenVPS" |
| `android/app/build.gradle.kts` | applicationId `dev.openvps.openvps_console`, minSdk 24 (Android 7.0), release signing from `android/key.properties` when that file exists |
| `android/app/src/main/kotlin/dev/openvps/openvps_console/MainActivity.kt` | `FlutterFragmentActivity`, which the biometric dialog needs |
| `android/app/src/main/res/values*/styles.xml` | AppCompat parents, which the biometric dialog needs |

The launcher icon is not in the repo. Download https://openvps.dev/apple-touch-icon.png to `assets/icon.png`.

```bash
flutter pub get
dart run flutter_launcher_icons
dart run flutter_native_splash:create
flutter build apk --release --no-shrink --target-platform android-arm --split-per-abi
```

Output: `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk`. Use `android-arm64` for 64-bit phones. Ready-made APKs are on the [Releases](https://github.com/OpenVPS/openvps-console/releases) page.

### Release signing

Release builds are signed with the debug key unless `android/key.properties` exists. Never commit that file or the keystore.

```
storeFile=/path/to/upload-keystore.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

Then `flutter build appbundle --release` gives you the `.aab` for Google Play. `.gitignore` already excludes `key.properties`, `*.jks` and `*.keystore`.

## Security

These are the facts you can check in the code, not a promise that the app is unbreakable.

- **The API key stays on the phone.** It is saved with `flutter_secure_storage`, which uses the Android Keystore and the iOS Keychain. It is not written to logs, preferences or any file you can read.
- **Two destinations only.** The app sends nothing except to `https://api.openvps.dev` and to the SSH server you connect to. There is no relay and no backend of ours in between. The one other outbound action is opening the privacy policy and terms links in your browser.
- **No analytics, no tracking, no ads.** The whole dependency list is in `pubspec.yaml`: `http`, `dartssh2`, `xterm`, `flutter_secure_storage`, `local_auth`, `url_launcher`. None of them report usage.
- **SSH runs from the phone to your server**, through `dartssh2`. The password lives in memory for the session. It is never written to disk; it is supplied again on the next connection, or you type it.
- **Host keys are trust on first use.** The first time you connect to a host and port, the app saves the key fingerprint and prints it in the terminal. If the key changes later, it refuses to connect and shows both fingerprints, so you can tap "Forget saved host key" after reinstalling the server. That catches a changed key. It cannot tell you the first connection went to the wrong machine, which is the known limit of trust on first use.
- **The app lock** asks for your biometric or device credential at start and after 30 seconds in the background. The API key is still stored on the device while the screen is locked; the lock protects the UI, not the storage.
- **The "API data" panel masks passwords**, so a screenshot of that debug view cannot leak them.

What this repo does not do: builds here are signed with the debug key unless you set up `key.properties` (see above), and the app does not pin certificates for the API host. It trusts the platform's TLS store there.

## License

MIT. See [LICENSE](LICENSE).
