# LABEEB Android release build

> **Moved 2026-12-01.** The AMEER app is no longer in this repository; it is `app/` in `aistarsphere/ameer`. Paths written here as `apps/ameer-assistance-app/…`, and the scripts `tool/build_qa_apk.sh`, `tool/check_android_build_rules.sh` and `tool/branding/`, now live there. This file is kept as a record and is maintained in the AMEER repository from now on.

Written for plan task G-03. Facts below were checked on the built artifacts on
2026-11-04; nothing here has been run on a device yet.

## One-time: the release key

Create `apps/ameer-assistance-app/android/key.properties` (never committed; ignored by
`android/.gitignore` together with `*.jks` / `*.keystore`):

```properties
storeFile=/absolute/path/to/labeeb-release.jks
storePassword=…
keyAlias=…
keyPassword=…
```

Create the key once and back it up outside the repository: losing it means
users cannot be updated. Play App Signing is recommended for the store.

## The three kinds of build

| Kind | Developer tools (`NEXA_DEV_TOOLS=true`) | Android | iOS |
|---|---|---|---|
| **Store release** | never | app bundle or APK signed with the release key (`key.properties`) | archive: `flutter build ipa` / Product ▸ Archive |
| **Internal QA** | yes | release APK signed with the **debug** key (`NEXA_DEBUG_SIGN=1`); version name ends in `-qa` | release build onto a tethered iPhone (`flutter build ios --release`, `flutter run --release`); not an archive |
| **Debug** | as you like | `flutter run` / `flutter build apk --debug` | `flutter run` |

A build with the developer tools shows a small `DEV` mark on the sign-in screen and in the app header.

### Store release

```bash
cd apps/ameer-assistance-app
# Android bundle (store): uses key.properties, shrinks code and resources
flutter build appbundle --release --dart-define-from-file=<release defines.json> \
  --build-name=1.1.0 --build-number=<CI run number> --obfuscate --split-debug-info=build/symbols
# Android side-load APK signed with the release key (one per ABI; arm64-v8a is the one to hand out)
flutter build apk --release --split-per-abi --dart-define-from-file=<release defines.json>
# iOS archive (store / TestFlight)
flutter build ipa --release --dart-define-from-file=<release defines.json>
```

The define file must not contain `NEXA_DEV_TOOLS=true`, and `NEXA_DEBUG_SIGN` must not be set.

### Internal QA build (developer tools on)

```bash
# Android: release APK, debug-signed, from the repository root
tool/build_qa_apk.sh <defines.json>            # extra flutter arguments may follow, e.g. --split-per-abi
# which runs, in apps/ameer-assistance-app:
NEXA_DEBUG_SIGN=1 flutter build apk --release --dart-define-from-file=<defines.json> --dart-define=NEXA_DEV_TOOLS=true

# iOS: release build for a tethered iPhone (not an archive)
cd apps/ameer-assistance-app
flutter build ios --release --dart-define-from-file=<defines.json> --dart-define=NEXA_DEV_TOOLS=true
```

* `NEXA_DEBUG_SIGN=1` **forces the debug key**, also on a machine that has `key.properties`. A QA build can
  therefore never be signed with the release key, whoever builds it.
* The Android QA build keeps the application id `com.starsphere.ameer` (Google sign-in and Firebase are tied to
  it). Its version name gets the suffix `-qa` (for example `1.1.0-qa`, visible in Android's app info and in
  `aapt2 dump badging`); the version code is unchanged. Because the signatures differ, Android refuses to
  install a QA build over a store build and the other way round: uninstall first (the app data is lost).
* `tool/build_qa_apk.sh` hands the define file to Flutter and does not read it. Values in the file are compiled
  into the APK: install it on team test phones only.
* `apps/ameer-assistance-app/tool/build_release_apk.sh` is the older variant for the development-token mode:
  the same build, after checking that the secrets file can sign in.

### Local release without developer tools

`NEXA_DEBUG_SIGN=1 flutter run --release` (or `flutter build apk --release`): debug-signed, not for
distribution, no `-qa` suffix.

### What is refused, and why

Android (`android/app/build.gradle.kts`, function `buildVerdict`; Gradle stops before any work):

| Request | Result | Why |
|---|---|---|
| app bundle with `NEXA_DEV_TOOLS=true` (any signing) | refused | a bundle only ever goes to a store |
| release APK with `NEXA_DEV_TOOLS=true`, signed with the release key (no `NEXA_DEBUG_SIGN=1`) | refused | a package signed with the release key can be distributed |
| release APK or bundle with neither `key.properties` nor `NEXA_DEBUG_SIGN=1` | refused | no silent debug-signed or unsigned release |
| release APK with `NEXA_DEV_TOOLS=true` and `NEXA_DEBUG_SIGN=1` | **allowed**: the QA build | debug-signed, `-qa` |
| release APK or bundle without developer tools, with `key.properties` or `NEXA_DEBUG_SIGN=1` | allowed | signed with the release key, or with the debug key when `NEXA_DEBUG_SIGN=1` |
| debug and profile builds | allowed | always debug-signed |

Note: `NEXA_DEBUG_SIGN=1` also wins for a bundle without developer tools; that bundle is debug-signed and a
store rejects it. Do not leave the variable set in a release shell.

`tool/check_android_build_rules.sh` replays this table as Gradle dry runs for the machine's key state.

iOS (`ios/scripts/check_dev_tools.sh`, run by the Runner build phase "Check Dev Tools"): an **archive**
(`ACTION=install`) of a **Release** configuration whose dart-defines contain `NEXA_DEV_TOOLS=true` fails.
Tested by `test/ios_dev_tools_guard_test.dart`.

* `flutter build ios --release` and `flutter run --release` (`ACTION=build`) are not affected: that is the
  iOS QA build.
* Debug and Profile configurations are not checked, also as an archive. Do not hand out a Profile archive.
* Product ▸ Archive in Xcode uses the dart-defines of the last `flutter build` / `flutter run`
  (`ios/Flutter/Generated.xcconfig`). If that was a QA build the archive is refused; run
  `flutter build ios --config-only --release --dart-define-from-file=<release defines.json>` first.

### Notes

* The version name/number come from the flags (CI sets the number); they
  default to `pubspec.yaml`.
* Keep `build/symbols` and `build/app/outputs/mapping/release/mapping.txt`
  with the build: they de-obfuscate crash reports.
* A store build contains no developer tools and no in-app token entry; the
  gateway URL, app id and language come from the `--dart-define` file.

## What the release build enforces (checked on the APK, 2026-11-04)

| Check | How | Result |
|---|---|---|
| No cleartext traffic | `aapt2 dump xmltree --file AndroidManifest.xml app-arm64-v8a-release.apk` | `usesCleartextTraffic=false` (debug and profile manifests set `true` for the local gateway) |
| Shrinking on | `isMinifyEnabled`/`isShrinkResources`, `proguard-rules.pro` | built; `mapping.txt` produced |
| Signing refused when missing | `flutter build apk --release` without key | Gradle error, no APK |
| In-call service declared | merged manifest | `CallForegroundService` present, type microphone |

## Size (`--split-per-abi`, debug-signed local build)

| ABI | Size |
|---|---|
| arm64-v8a | 96.7 MB |
| armeabi-v7a | 79.8 MB |
| x86_64 | 108.5 MB |

The size is dominated by the ONNX Runtime and the speaker model (see
`ANDROID-ASSISTANT-REPORT.md`); moving the model to an on-demand asset is task
G-01/h6.

## Not done / not verified

* **Not run on a device.** R8 can remove code reached only by JNI or
  reflection (WebRTC). The keep rules are a first version; a
  release smoke run on the Xiaomi and the Nubia (call) is required before distribution (T-M12-06).
* No release key exists yet; no `appbundle` was built (it needs the key).
* `NexaEnvironment`: real-backend builds still use `staging` policies; a
  `production` policy for the Beta build is a product decision (certificate
  pinning, verbose logs off) and is open.
* The gateway is reached by IP (`https://52.58.22.19/nexa/api`); a hostname
  with a normal certificate is a backend item.
