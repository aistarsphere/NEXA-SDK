#!/usr/bin/env bash
# Internal TEST release APK for AMEER (Android). NOT for distribution.
#
# There is no production login service yet; the only sign-in is the
# development SDK token from the secrets file. A release build keeps that
# token only with NEXA_DEV_TOOLS=true, so this script adds it explicitly and
# signs with the debug key (NEXA_DEBUG_SIGN=1). The token is compiled into
# the APK: install it on your own test phones only.
#
# Refuses to build when the secrets file cannot sign in (instead of silently
# producing an APK that shows "assistant not connected").
#
#   apps/ameer-assistance-app/tool/build_release_apk.sh [path/to/nexa_dev.json]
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
NEXA_DEBUG_SIGN=1 flutter build apk --release \
  --dart-define-from-file="$SECRETS" \
  --dart-define=NEXA_DEV_TOOLS=true
echo
echo "INTERNAL TEST release (dev token inside, debug-signed; do not distribute):"
echo "$(pwd)/build/app/outputs/flutter-apk/app-release.apk"
