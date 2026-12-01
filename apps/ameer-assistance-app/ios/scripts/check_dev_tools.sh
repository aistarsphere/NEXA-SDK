#!/bin/sh
# AUTH-12 (iOS): a store build must never carry the developer tools.
#
# Run by the "Check Dev Tools" build phase of the Runner target. Stops the
# build when all three hold:
#   * CONFIGURATION is Release (also Release-<flavor>),
#   * ACTION is install: an archive, i.e. `flutter build ipa` or
#     Product > Archive, the only way to a store or TestFlight package,
#   * DART_DEFINES contains NEXA_DEV_TOOLS=true.
#
# `flutter build ios --release` / `flutter run --release` for a tethered QA
# iPhone (ACTION = build) and Debug / Profile builds are not affected.
#
# Flutter passes --dart-define values in DART_DEFINES: comma-separated
# entries, each the base64 of KEY=value. Other entries may hold secrets:
# this script never prints DART_DEFINES or a decoded entry.
set -eu

case "${CONFIGURATION:-}" in
  Release*) ;;
  *) exit 0 ;;
esac
[ "${ACTION:-}" = "install" ] || exit 0

old_ifs=$IFS
IFS=,
for entry in ${DART_DEFINES:-}; do
  IFS=$old_ifs
  define=$(printf '%s' "$entry" | base64 --decode 2>/dev/null || true)
  if [ "$define" = "NEXA_DEV_TOOLS=true" ]; then
    echo "error: NEXA_DEV_TOOLS=true is for internal QA builds only and must not be in an archive (CONFIGURATION=${CONFIGURATION}, ACTION=${ACTION})." >&2
    echo "error: Store / TestFlight build: flutter build ipa --release --dart-define-from-file=<release defines.json> without NEXA_DEV_TOOLS. In Xcode, Product > Archive reuses the defines of the last flutter build: run 'flutter build ios --config-only --release --dart-define-from-file=<release defines.json>' first." >&2
    echo "error: Internal QA build with developer tools (tethered iPhone, not an archive): flutter build ios --release --dart-define-from-file=<defines.json> --dart-define=NEXA_DEV_TOOLS=true. See docs/mobile/RELEASE.md." >&2
    exit 1
  fi
done
exit 0
