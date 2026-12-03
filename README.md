# OpenVPS Console

Small Flutter app (Android and iPhone): sign in with an OpenVPS API key, list your servers, open an SSH terminal.

- API: `https://api.openvps.dev/v1`, `Authorization: Bearer <key>`.
- Key scopes needed: `profile:read`, `services:read`, and `services:credentials` (so the app can pre-fill the SSH password).
- Server list: `GET /v1/services` (name, status, IPv4).
- SSH screen: host `ipv4`, port `ssh_port`, user `ssh_username`, password `root_password` when the API returns it. You can edit all fields and paste a private key.
- The key is stored on the device with flutter_secure_storage. Nothing is sent anywhere except api.openvps.dev and your server.

## Build

Needs Flutter 3.x (Dart 3.3+), JDK 17 and the Android SDK.

```
flutter create . --platforms=android,ios --org dev.openvps --project-name openvps_console
```

That regenerates the platform folders. Then keep the files in this repo (it overwrites lib/main.dart only if you let it, so restore it from git if needed):

1. `android/app/src/main/AndroidManifest.xml` here adds the INTERNET permission and sets the app name "OpenVPS". Copy it over the generated one.
2. `android/app/build.gradle.kts` here sets applicationId dev.openvps.openvps_console and minSdk 24. Release builds are signed with the debug key (fine for sideloading, not for a store). Copy it over the generated one.
3. The icon is `assets/icon.png` (not in git). Download https://openvps.dev/apple-touch-icon.png to `assets/icon.png`.

```
flutter pub get
dart run flutter_launcher_icons
dart run flutter_native_splash:create
flutter build apk --release --no-shrink --target-platform android-arm --split-per-abi
```

Output: `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk`. Use `android-arm64` for 64-bit phones.

Releases (APK files) are on the Releases page of this repo.
