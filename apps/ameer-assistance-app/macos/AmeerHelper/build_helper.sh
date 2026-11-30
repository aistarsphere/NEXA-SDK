#!/usr/bin/env bash
# Builds AmeerHelper.app (menu-bar wake helper) and, with --embed APP,
# places it in APP/Contents/Library/LoginItems/. Called by the Runner's
# "Embed AMEER helper" build phase, so `flutter build macos` produces an
# AMEER.app with the helper inside. Steps:
#   1. ./fetch_onnxruntime.sh (verified ONNX Runtime 1.29.0, arm64)
#   2. swift build -c release
#   3. bundle: executable, Info.plist, wake models (from the Android
#      plugin assets: one source of truth), libonnxruntime.1.dylib in
#      Contents/Frameworks (@rpath), licence notices
#   4. sign nested code first (dylib, then the app) with the hardened
#      runtime, using Xcode's identity when given (else ad-hoc).
set -euo pipefail
export LC_ALL=C
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../../.." && pwd)"
ASSETS="$REPO/packages/star_sphere_assistant/android/src/main/assets/nexa_assistant/wake"
EMBED=""
IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:-}"
[[ -z "$IDENTITY" ]] && IDENTITY="-"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --embed) EMBED="$2"; shift 2 ;;
    --identity) IDENTITY="$2"; shift 2 ;;
    *) echo "usage: $0 [--embed AMEER.app] [--identity ID]" >&2; exit 2 ;;
  esac
done

"$HERE/fetch_onnxruntime.sh"

# Xcode's build settings must not leak into SwiftPM (SDK/arch/flags).
env -i PATH="/usr/bin:/bin:/usr/sbin:/sbin" HOME="$HOME" \
  ${DEVELOPER_DIR:+DEVELOPER_DIR="$DEVELOPER_DIR"} \
  swift build -c release --package-path "$HERE" --product AmeerHelper >/dev/null
BIN="$(env -i PATH="/usr/bin:/bin" HOME="$HOME" swift build -c release --package-path "$HERE" --show-bin-path)"

OUT="$HERE/build/AmeerHelper.app"
rm -rf "$HERE/build"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Frameworks" "$OUT/Contents/Resources/wake"
cp "$BIN/AmeerHelper" "$OUT/Contents/MacOS/AmeerHelper"
# Only the bundle's own Frameworks dir: drop the build machine's Vendor rpath.
for rp in $(otool -l "$OUT/Contents/MacOS/AmeerHelper" | awk '/LC_RPATH/{getline;getline;print $2}'); do
  case "$rp" in /usr/lib/swift|@executable_path/../Frameworks) ;; *) install_name_tool -delete_rpath "$rp" "$OUT/Contents/MacOS/AmeerHelper" ;; esac
done
cp "$HERE/Vendor/onnxruntime/lib/libonnxruntime.1.dylib" "$OUT/Contents/Frameworks/"
for f in melspectrogram.onnx embedding_model.onnx phrases.json amir.bin; do
  cp "$ASSETS/$f" "$OUT/Contents/Resources/wake/"
done
cp "$HERE/Vendor/onnxruntime/ThirdPartyNotices.txt" "$OUT/Contents/Resources/ONNXRuntime-ThirdPartyNotices.txt"
cp "$HERE/LICENSES.txt" "$OUT/Contents/Resources/LICENSES.txt"

VERSION="${FLUTTER_BUILD_NAME:-1.1.0}"
BUILD="${FLUTTER_BUILD_NUMBER:-1}"
cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key><string>com.nexa.ameer.helper</string>
	<key>CFBundleExecutable</key><string>AmeerHelper</string>
	<key>CFBundleName</key><string>AMEER Wake</string>
	<key>CFBundleDisplayName</key><string>AMEER Wake</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>$VERSION</string>
	<key>CFBundleVersion</key><string>$BUILD</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>LSMinimumSystemVersion</key><string>14.0</string>
	<key>LSUIElement</key><true/>
	<key>NSPrincipalClass</key><string>NSApplication</string>
	<key>NSMicrophoneUsageDescription</key>
	<string>AMEER listens on this Mac for «أمير». The audio stays on this Mac and is not recorded or sent.</string>
</dict>
</plist>
PLIST

ENT="$HERE/AmeerHelper.entitlements"
if [[ "$IDENTITY" == "-" ]]; then
  # Ad-hoc (local development): no Team ID, so the hardened runtime's
  # library validation would refuse the bundled dylib. A real Developer ID
  # build signs both with one team and keeps library validation on.
  ENT="$HERE/build/AmeerHelper.adhoc.entitlements"
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.cs.disable-library-validation bool true" \
    -c "Add :com.apple.security.device.audio-input bool true" "$ENT" >/dev/null
fi
codesign --force --options runtime --timestamp=none --sign "$IDENTITY" "$OUT/Contents/Frameworks/libonnxruntime.1.dylib"
codesign --force --options runtime --timestamp=none --entitlements "$ENT" --sign "$IDENTITY" "$OUT"
codesign --verify --deep --strict "$OUT"

if [[ -n "$EMBED" ]]; then
  DEST="$EMBED/Contents/Library/LoginItems"
  mkdir -p "$DEST"
  rm -rf "$DEST/AmeerHelper.app"
  cp -R "$OUT" "$DEST/"
  echo "build_helper: embedded in $DEST/AmeerHelper.app"
else
  echo "build_helper: $OUT"
fi
