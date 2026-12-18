#!/usr/bin/env bash
# Stops with a clear message unless the `flutter` and `dart` on PATH are the
# pinned toolchain. The version lives in one place, tool/flutter-version (the
# CI workflow installs that same version). A different `dart` formats the
# sources differently, so the format check is only meaningful with this one.
set -euo pipefail
cd "$(dirname "$0")/.."
WANT="$(tr -d '[:space:]' <tool/flutter-version)"
fail() {
  echo "TOOLCHAIN ERROR: $1" >&2
  echo "  This repository is pinned to Flutter $WANT (tool/flutter-version)." >&2
  echo "  Put that SDK's bin/ first on PATH, e.g. PATH=\"\$HOME/development/flutter-$WANT/bin:\$PATH\"." >&2
  exit 1
}
[ -n "$WANT" ] || { echo "TOOLCHAIN ERROR: tool/flutter-version is empty." >&2; exit 1; }
command -v flutter >/dev/null 2>&1 || fail "no 'flutter' on PATH."
command -v dart >/dev/null 2>&1 || fail "no 'dart' on PATH."
field() { sed -n "s/.*\"$1\": *\"\([^\" ]*\).*/\1/p" | head -n 1; }
MACHINE="$(flutter --version --machine 2>/dev/null || true)"
HAVE="$(printf '%s\n' "$MACHINE" | field frameworkVersion)"
FLUTTER_DART="$(printf '%s\n' "$MACHINE" | field dartSdkVersion)"
[ -n "$HAVE" ] || fail "could not read the version of $(command -v flutter)."
[ "$HAVE" = "$WANT" ] || fail "'flutter' on PATH is $HAVE ($(command -v flutter)), not $WANT."
PATH_DART="$( (dart --version 2>&1 || true) | sed -n 's/.*Dart SDK version: \([^ ]*\).*/\1/p' | head -n 1)"
[ -n "$PATH_DART" ] || fail "could not read the version of $(command -v dart)."
[ "$PATH_DART" = "$FLUTTER_DART" ] ||
  fail "'dart' on PATH is $PATH_DART ($(command -v dart)), but Flutter $WANT ships Dart $FLUTTER_DART."
echo "toolchain: Flutter $HAVE, Dart $PATH_DART"
