#!/usr/bin/env bash
# Format check, static analysis and tests for every package.
#
# Every stage runs even when an earlier one failed. The end of the output is
# a PASS/FAIL line per stage, the number of skipped tests, and RESULT; the
# exit status is 1 when any stage failed. Logs and JSON test reports are
# written to build/ci-reports/ (see tool/gate_lib.sh).
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=tool/gate_lib.sh
. tool/gate_lib.sh

# Wrong toolchain: stop at once, nothing below would mean anything.
if [ -z "${GATE_NESTED:-}" ]; then ./tool/toolchain.sh; fi
gate_init

# build/ folders hold iOS / macOS SwiftPM checkouts (third-party Dart); format only sources.
stage "format" dart format --output=none --set-exit-if-changed \
  packages/*/lib packages/*/test tools apps/*/lib apps/*/test apps/*/integration_test
stage "analyze" flutter analyze packages apps tools

DART_PKGS="packages/star_sphere_core tools/nexa_reference_gateway"
FLUTTER_PKGS="packages/star_sphere_ui packages/star_sphere_realtime packages/star_sphere_device
  packages/star_sphere_assistant packages/star_sphere_sdk tools/legacy_consumer
  apps/ameer-assistance-app apps/star_sphere_example"
for pkg in $DART_PKGS; do test_stage dart "$pkg"; done
for pkg in $FLUTTER_PKGS; do test_stage flutter "$pkg"; done

# A package with a test/ folder that is not listed above would never be tested.
# shellcheck disable=SC2086
stage "every test folder is in the gate" all_tested $DART_PKGS $FLUTTER_PKGS

if [ -n "${GATE_NESTED:-}" ]; then exit 0; fi # ci.sh prints the summary
gate_summary "check" || exit 1
echo "ALL CHECKS PASSED"
