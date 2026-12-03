# OpenVPS Console

Small Flutter app (Android and iPhone): sign in with an OpenVPS API key, list your servers, open an SSH terminal.

- API: `https://api.openvps.dev/v1`, `Authorization: Bearer <key>`.
- Key scopes needed: `profile:read`, `services:read`, and `services:credentials` (so the app can pre-fill the SSH password).
- Server list: `GET /v1/services`, only items with `serviceType == vps` are shown (name, status, IPv4). A non-VPS item never opens the SSH screen.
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

## Security notes

- API key: kept in flutter_secure_storage (Android Keystore / iOS Keychain). SSH passwords are never saved; they come from the API per connection, or you type them.
- SSH host key: trust on first use. The key fingerprint is saved per host:port; if it changes the app refuses to connect until you tap "Forget saved host key".
- Optional biometric / screen-lock gate (menu > Lock with biometrics), asked on start and after 30 s in the background.
- Privacy policy and terms open the pages on openvps.dev.

## Release signing

Release builds are signed with the debug key unless `android/key.properties` exists (never commit it or the keystore):

```
storeFile=/path/to/upload-keystore.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

Then `flutter build appbundle --release` gives the .aab for Google Play.

Platform files to copy over the generated ones after `flutter create`: `android/app/src/main/AndroidManifest.xml`, `android/app/build.gradle.kts`, `android/app/src/main/kotlin/dev/openvps/openvps_console/MainActivity.kt` (FlutterFragmentActivity, needed for biometrics), and the four `android/app/src/main/res/values*/styles.xml` files (AppCompat parents, needed for the biometric dialog). All are in this repo at those paths.

Releases (APK files) are on the Releases page of this repo.
