#!/usr/bin/env bash
# Internal QA build of AMEER for Android: a release APK WITH the developer
# tools, signed with the debug key. Never for a store, never distributed
# outside the team.
#
#   tool/build_qa_apk.sh <defines.json> [extra flutter build arguments]
#   e.g. tool/build_qa_apk.sh ~/secrets/ameer.json --split-per-abi
#
# It runs, in apps/ameer-assistance-app:
#   NEXA_DEBUG_SIGN=1 flutter build apk --release \
#     --dart-define-from-file=<defines.json> --dart-define=NEXA_DEV_TOOLS=true
#
# NEXA_DEBUG_SIGN=1 forces the debug key even when android/key.properties
# (the release key) exists, so the result can never be a store-signed
# package; its version name ends in "-qa" and the app shows a DEV mark.
# The define file is only handed to Flutter: this script does not read it
# and prints no value from it. FLUTTER=/path/to/flutter picks the toolchain.
set -euo pipefail
if [ $# -lt 1 ]; then
  echo "usage: tool/build_qa_apk.sh <defines.json> [extra flutter build arguments]" >&2
  exit 2
fi
DEFINES=$1
shift
if [ ! -f "$DEFINES" ]; then
  echo "ERROR: define file not found: $DEFINES" >&2
  exit 2
fi
DEFINES="$(cd "$(dirname "$DEFINES")" && pwd)/$(basename "$DEFINES")"
FLUTTER=${FLUTTER:-flutter}
cd "$(dirname "$0")/../apps/ameer-assistance-app"

echo "Internal QA APK: release mode, developer tools ON, debug-signed (not for a store)."
# Extra arguments may hold values (--dart-define=...): only their count is shown.
echo "+ NEXA_DEBUG_SIGN=1 $FLUTTER build apk --release --dart-define-from-file=$DEFINES --dart-define=NEXA_DEV_TOOLS=true (+ $# extra argument(s))"
NEXA_DEBUG_SIGN=1 "$FLUTTER" build apk --release \
  --dart-define-from-file="$DEFINES" \
  --dart-define=NEXA_DEV_TOOLS=true "$@"
echo
echo "QA APK(s), debug-signed, version name ends in -qa. Do not distribute:"
ls "$(pwd)"/build/app/outputs/flutter-apk/*-release.apk
