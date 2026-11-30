#!/usr/bin/env bash
# Format check, static analysis and tests for every package.
set -euo pipefail
cd "$(dirname "$0")/.."
echo "== format"
# build/ folders hold iOS / macOS SwiftPM checkouts (third-party Dart); format only sources.
dart format --output=none --set-exit-if-changed packages/*/lib packages/*/test tools apps/*/lib apps/*/test apps/*/integration_test
echo "== analyze"
flutter analyze packages apps tools
for pkg in packages/star_sphere_core tools/nexa_reference_gateway; do
  echo "== dart test: $pkg"; (cd "$pkg" && dart test)
done
for pkg in packages/star_sphere_ui packages/star_sphere_realtime packages/star_sphere_device packages/star_sphere_assistant packages/star_sphere_sdk tools/legacy_consumer apps/ameer-assistance-app apps/star_sphere_example; do
  echo "== flutter test: $pkg"; (cd "$pkg" && flutter test)
done
echo "ALL CHECKS PASSED"
