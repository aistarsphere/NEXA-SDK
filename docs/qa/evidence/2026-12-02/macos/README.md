# macOS target: status, identity and first launch (run on 2026-12-01)

Question from the owner: is the macOS target supported or abandoned, and if it stays, fix its old identifiers.
Result: it is a **development / QA target** (not a product platform). Its identity was corrected; nothing was removed.

| | |
|---|---|
| Branch | `fu2/macos` |
| Build | `~/development/flutter-3.47.7/bin/flutter build macos --debug` in `apps/ameer-assistance-app` (no dart-defines) |
| Machine | Apple Silicon Mac, Xcode 27.0, macOS SDK 27.0 |

## Why it is a development target and not an abandoned one

- 12 commits touched `macos/` between 2026-11-23 (runner added) and 2026-12-01; the removal commit `d5fd369` kept the
  window shell on purpose and `6746f4b` gave it the AMEER icon.
- `apps/ameer-assistance-app/tool/build_release_macos.sh` builds an internal test release ("NOT for distribution").
- `lib/desktop/` is wired into `main.dart` and `host_permission_handler.dart`, and `test/desktop_call_guard_test.dart`
  covers the quit-during-call guard.
- This Mac has an application-support folder of the old bundle id, so the app has been run here (existence only; not opened).
- Against: CI runs on Ubuntu and never builds it; no macOS Firebase app (`firebase_options.dart` throws for macOS, push
  starts on Android / iOS only); no Google client (`GIDClientID`, URL scheme) in `macos/Runner/Info.plist`; no
  development team.

## What changed

| Item | Before | After |
|---|---|---|
| Bundle id (`Configs/AppInfo.xcconfig`) | `com.nexa.ameer` | `com.starsphere.ameer` |
| Copyright | `Copyright © 2026 com.nexa. …` | `Copyright © 2026 Star Sphere. …` |
| `MainMenu.xib` (6 places) | `APP_NAME` | `AMEER` |
| `DesktopBridge.swift` log subsystem | `com.nexa.ameer` | `com.starsphere.ameer` |
| RunnerTests bundle id / `TEST_HOST` | `com.nexa.nexaExample.RunnerTests`, host `nexa_example.app` (does not exist) | `com.starsphere.ameer.RunnerTests`, host `AMEER.app` |

Nothing outside the repository is registered for the macOS bundle id: no `GoogleService-Info.plist`, no macOS Firebase
app, no OAuth client, no URL scheme, no keychain access group, no team or provisioning profile (ad-hoc signing).

Left as it was, on purpose:
- `com.nexa.ameer.helperQuit` in `DesktopBridge.swift`: the menu-bar helper of builds before 2026-12-01 listens for
  this exact name.
- `nexa_example.app` as the product reference name in `project.pbxproj` / `Runner.xcscheme`: not visible (the built
  product is `AMEER.app`), and it follows the Dart package name, which is unchanged.
- Sandbox, entitlements and signing settings (see `codesign.txt`): sandbox off, network client, microphone, JIT and
  `get-task-allow` in debug; ad-hoc signature, no team.

Effect on a developer's Mac: local data is keyed to the bundle id (application-support folder with the installation id
and QA records, preferences, microphone permission). The first start with the new id has empty local data and asks for
the microphone again; the old `~/Library/Application Support/com.nexa.ameer` folder is left behind.

## Results

| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | `plutil -lint` on `Info.plist`, both entitlements files, `project.pbxproj`; `MainMenu.xib` is well-formed XML | PASS | |
| 2 | `xcodebuild -list`: targets and the `Runner` scheme are listed | PASS | |
| 3 | `flutter build macos --debug` | PASS | `AMEER.app` |
| 4 | Built Info.plist: name AMEER, bundle id `com.starsphere.ameer`, Star Sphere copyright, icon file `AppIcon` | PASS | `built-info-plist.txt` |
| 5 | Built `AppIcon.icns` is the AMEER symbol on the brown rounded square | PASS | `built-app-icon-256.png` |
| 6 | `codesign --verify --deep --strict` on a freshly built bundle | PASS | `codesign.txt` |
| 7 | The app starts and shows its window (development mode, no secrets: the history cannot load, which is expected) | PASS | `first-window.png` |
| 8 | Menu bar says AMEER; the app menu has About AMEER, Hide AMEER, Quit AMEER; the window title is AMEER | PASS | `menu-bar.png`, `menu-titles.txt` |
| 9 | The app quits on request (no call running) | PASS | |
| 10 | `xcodebuild build-for-testing` (failed before: "Could not find test host … nexa_example.app") | PASS | |
| 11 | Running the native `RunnerTests` | NOT TESTED | the run did not finish within 4 minutes and was stopped |
| 12 | Sign-in (dev token, Google, AMEER account), chat against a backend, a voice call, the microphone prompt, quit during a call | NOT TESTED | no secrets were used |
| 13 | Release build (`tool/build_release_macos.sh`), Dock / Finder icon as drawn by the system | NOT TESTED | |
| 14 | `flutter analyze packages apps tools` | PASS | 0 issues |
| 15 | `flutter test` in `apps/ameer-assistance-app` | PASS | 338 tests (334 + 4 new in `branding_test.dart`, "macos identity") |

Note on 6: after an incremental rebuild that followed an `xcodebuild` run with another derived-data folder, the same
check reported `objective_c.framework` as modified; deleting the built bundle and building again cleared it.
