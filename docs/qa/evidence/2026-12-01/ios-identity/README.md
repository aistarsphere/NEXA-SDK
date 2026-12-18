# iOS identity: AMEER / أمير name, icon and launch screen (2026-12-01)

Defect: the iOS Home Screen showed the old name (LABEEB) and the Flutter
template icon. Fix: commit `b84da37` (iOS), `6746f4b` (macOS icon files).

| | |
|---|---|
| Branch | `followup/ios` |
| Build | `~/development/flutter-3.47.7/bin/flutter build ios --simulator --debug` in `apps/ameer-assistance-app` (no dart-defines, no `Google.xcconfig`) |
| Simulator | iPhone 18 Pro (clean, the app was not installed before), `xcrun simctl install` |
| Arabic run | `AppleLanguages = (ar)`, `AppleLocale = ar_IQ`, simulator rebooted; restored to `(en-IQ, ar-IQ)` / `en_IQ` afterwards |

## Results

| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Built Info.plist: `CFBundleDisplayName` and `CFBundleName` = AMEER, bundle id `com.starsphere.ameer`, `CFBundleLocalizations` = en, ar, `CFBundleIcons` = AppIcon | PASS | `built-app.txt` |
| 2 | Built app has `AppIcon60x60@2x.png`, `Assets.car` (AppIcon, LaunchImage, LaunchBackground), `en.lproj` and `ar.lproj/InfoPlist.strings` | PASS | `built-app.txt` |
| 3 | Source icons: 15 PNG files, all `hasAlpha: no` (`sips -g hasAlpha`), square corners, sizes of `Contents.json` | PASS | `branding_test.dart` (ios identity) |
| 4 | Home Screen, English: AMEER icon and the label "AMEER" | PASS | `home_en.png` |
| 5 | Home Screen, Arabic: AMEER icon and the label "أمير" | PASS | `home_ar.png` |
| 6 | Launch screen, light: the symbol on `#F7F3F0` | PASS | `launch_light.png` |
| 7 | Launch screen, dark: the symbol on `#110D0B` | PASS | `launch_dark.png` |
| 8 | The app starts (development mode, no secrets: the history cannot load, which is expected) | PASS | `first_screen_en.png` |
| 9 | Usage texts say AMEER (English, built Info.plist) and are in Arabic in `ar.lproj` | PASS (files) | `built-app.txt` |
| 10 | The permission prompts as iOS shows them (English and Arabic) | NOT TESTED | no prompt was opened |
| 11 | Real iPhone, release build, App Store icon validation | NOT TESTED | |
| 12 | macOS icon as the Dock / Finder show it | NOT TESTED | only the PNG files were checked |
| 13 | `flutter analyze packages apps tools` | PASS | 0 issues |
| 14 | `flutter test` in `apps/ameer-assistance-app` | PASS | 349 tests |

Seen and not changed (outside this task): with the device in Arabic the first
screen of this development build was still in English.
