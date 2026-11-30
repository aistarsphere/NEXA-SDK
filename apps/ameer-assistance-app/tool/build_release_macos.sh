#!/usr/bin/env bash
# Internal TEST release of AMEER for macOS (Apple Silicon). NOT for distribution.
#
# Same sign-in situation as tool/build_release_apk.sh: the only sign-in is
# the development SDK token, kept in a release build only with
# NEXA_DEV_TOOLS=true. The build embeds the «أمير» wake helper
# (Contents/Library/LoginItems/AmeerHelper.app; ONNX Runtime fetched and
# verified by macos/AmeerHelper/fetch_onnxruntime.sh). Signed ad-hoc
# ("Sign to Run Locally"): runs on this Mac, not notarised.
#
#   apps/ameer-assistance-app/tool/build_release_macos.sh [path/to/nexa_dev.json]
set -euo pipefail
cd "$(dirname "$0")/.."
SECRETS="${1:-$HOME/.nexa/nexa_dev.json}"
if [ ! -f "$SECRETS" ]; then
  echo "ERROR: secrets file not found: $SECRETS" >&2; exit 2
fi
# Checks key presence and non-emptiness only; never prints values.
python3 - "$SECRETS" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
need = ["NEXA_REAL_BACKEND", "NEXA_GATEWAY_URL", "NEXA_APP_ID", "NEXA_DEV_SDK_TOKEN"]
missing = [k for k in need if not str(d.get(k, "")).strip()]
if str(d.get("NEXA_REAL_BACKEND", "")).lower() != "true":
    missing.append("NEXA_REAL_BACKEND=true")
if not str(d.get("NEXA_GATEWAY_URL", "")).startswith("https://"):
    missing.append("https NEXA_GATEWAY_URL")
if missing:
    print("ERROR: the secrets file cannot sign in to the real backend; missing: "
          + ", ".join(missing), file=sys.stderr)
    sys.exit(3)
PY
flutter build macos --release \
  --dart-define-from-file="$SECRETS" \
  --dart-define=NEXA_DEV_TOOLS=true
APP="$(pwd)/build/macos/Build/Products/Release/AMEER.app"
codesign --verify --deep --strict "$APP"
test -x "$APP/Contents/Library/LoginItems/AmeerHelper.app/Contents/MacOS/AmeerHelper"
echo
echo "INTERNAL TEST release (dev token inside, ad-hoc signed; do not distribute):"
echo "$APP"
