#!/usr/bin/env bash
# Repeatable code generation: freezed/json/retrofit/injectable + gen-l10n.
set -euo pipefail
cd "$(dirname "$0")/.."
for pkg in packages/star_sphere_core packages/star_sphere_sdk; do
  echo "== build_runner: $pkg"
  (cd "$pkg" && dart run build_runner build --delete-conflicting-outputs)
done
echo "== gen-l10n: packages/star_sphere_ui"
(cd packages/star_sphere_ui && flutter gen-l10n)
