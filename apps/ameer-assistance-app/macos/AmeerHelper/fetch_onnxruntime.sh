#!/usr/bin/env bash
# Fetches ONNX Runtime 1.29.0 for the macOS wake helper (the same version
# the Android plugin uses). The only way the runtime enters a build.
#
# Source: Microsoft's official artefacts on Maven Central (MIT licence):
#   com.microsoft.onnxruntime:onnxruntime:1.29.0          -> osx-aarch64 libonnxruntime.dylib
#   com.microsoft.onnxruntime:onnxruntime-android:1.29.0  -> the C API headers
# Each download is checked against the .sha1 Maven Central publishes AND
# against the hashes pinned below; the dylib must be arm64. Output goes to
# Vendor/onnxruntime (git-ignored). Idempotent: a verified copy is kept.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"

VERSION=1.29.0
BASE=https://repo1.maven.org/maven2/com/microsoft/onnxruntime
JAR_SHA1=9a88b9b20a8422104cce84852728c2ba34676855
JAR_SHA256=5933bbc0c6c4d89afc04bf7c11011de23a947509c1352e5bf5936e62a84e4d10
AAR_SHA1=22c4a984c9c6f86c188b4d5ae792527db4527889
AAR_SHA256=e97540ca78fe36f6fe2013f82843414fb843b6c7681fb04644cba5e1406662dd

OUT=Vendor/onnxruntime
STAMP="$OUT/.verified-$VERSION"
if [[ -f "$STAMP" && -f "$OUT/lib/libonnxruntime.1.dylib" && -f "$OUT/include/onnxruntime_c_api.h" ]]; then
  exit 0
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fetch() { # url sha1 sha256 dest
  local url=$1 sha1=$2 sha256=$3 dest=$4 published
  echo "fetch_onnxruntime: downloading $(basename "$url")"
  curl -fsSL --retry 3 -o "$dest" "$url"
  published=$(curl -fsSL --retry 3 "$url.sha1" | tr -d '[:space:]' | cut -c1-40)
  [[ "$published" == "$sha1" ]] || { echo "published sha1 changed for $url: $published" >&2; exit 1; }
  echo "$sha1  $dest" | shasum -a 1 -c - >/dev/null || { echo "sha1 mismatch: $url" >&2; exit 1; }
  echo "$sha256  $dest" | shasum -a 256 -c - >/dev/null || { echo "sha256 mismatch: $url" >&2; exit 1; }
}

fetch "$BASE/onnxruntime/$VERSION/onnxruntime-$VERSION.jar" $JAR_SHA1 $JAR_SHA256 "$TMP/ort.jar"
fetch "$BASE/onnxruntime-android/$VERSION/onnxruntime-android-$VERSION.aar" $AAR_SHA1 $AAR_SHA256 "$TMP/ort.aar"

unzip -q -o "$TMP/ort.jar" 'ai/onnxruntime/native/osx-aarch64/libonnxruntime.dylib' ThirdPartyNotices.txt -d "$TMP/jar"
unzip -q -o "$TMP/ort.aar" 'headers/*' -d "$TMP/aar"
DYLIB="$TMP/jar/ai/onnxruntime/native/osx-aarch64/libonnxruntime.dylib"

lipo -info "$DYLIB" | grep -q 'architecture: arm64' || { echo "not an arm64 dylib" >&2; lipo -info "$DYLIB" >&2; exit 1; }
file "$DYLIB" | grep -q 'Mach-O 64-bit dynamically linked shared library arm64' || { file "$DYLIB" >&2; exit 1; }
# The runtime must need nothing outside macOS itself.
if otool -L "$DYLIB" | tail -n +2 | awk '{print $1}' | grep -v -E '^(/System/Library/|/usr/lib/|@rpath/libonnxruntime\.1\.dylib)'; then
  echo "unexpected dylib dependency (above)" >&2; exit 1
fi
otool -D "$DYLIB" | tail -1 | grep -qx '@rpath/libonnxruntime.1.dylib' || { echo "unexpected install name" >&2; exit 1; }
grep -q "#define ORT_API_VERSION 29" "$TMP/aar/headers/onnxruntime_c_api.h" || { echo "header is not API 29" >&2; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT/lib" "$OUT/include"
cp "$DYLIB" "$OUT/lib/libonnxruntime.1.dylib"
ln -s libonnxruntime.1.dylib "$OUT/lib/libonnxruntime.dylib"
cp "$TMP/aar/headers/"*.h "$TMP/aar/headers/"*.inc "$OUT/include/"
cp "$TMP/jar/ThirdPartyNotices.txt" "$OUT/ThirdPartyNotices.txt"
touch "$STAMP"
echo "fetch_onnxruntime: ONNX Runtime $VERSION (arm64) verified in $OUT"
