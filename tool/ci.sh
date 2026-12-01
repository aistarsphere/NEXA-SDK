#!/usr/bin/env bash
# The gate a change must pass before it is merged (plan G-05). The CI
# workflow (.github/workflows/ci.yml) runs exactly this script:
#   format + analyze + every package's tests (check.sh),
#   generated files in sync, a debug APK builds, Kotlin unit tests.
# Needs the Flutter version of tool/flutter-version, the Android SDK and a
# JDK 17. No secret, token, signing key or untracked file is needed.
#
# Every stage runs even when an earlier one failed; the end of the output is
# a PASS/FAIL line per stage and the exit status is 1 when any failed.
# Logs, JSON test reports and JUnit XML go to build/ci-reports/.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=tool/gate_lib.sh
. tool/gate_lib.sh

./tool/toolchain.sh
gate_init
export GATE_NESTED=1

# check.sh records its own stages; this only catches it stopping early.
./tool/check.sh || gate_record FAIL "check.sh" 0 "stopped before its last stage (exit $?)"

# The committed generated files must be what the generators produce now.
# Compared before/after, so a local run with unrelated uncommitted work is
# not blamed on the generators; in a clean checkout it is the strict check.
tree_state() { git status --porcelain -- packages apps && git diff -- packages apps | git hash-object --stdin; }
generated_in_sync() {
  local before after
  before="$(tree_state)" || return 1
  ./tool/gen.sh || return 1
  after="$(tree_state)" || return 1
  if [ "$before" != "$after" ]; then
    echo "Generated files differ from the committed ones; run tool/gen.sh and commit:" >&2
    git status --short -- packages apps >&2
    git diff --stat -- packages apps >&2
    return 1
  fi
  echo "generated files are up to date"
}
stage "generated files are up to date" generated_in_sync

APP=apps/ameer-assistance-app
build_apk() { (cd "$APP" && flutter build apk --debug); }
stage "android: debug APK" build_apk

# gradlew and local.properties are not committed; the APK build writes them.
kotlin_tests() {
  (cd "$APP/android" && ./gradlew :star_sphere_assistant:testDebugUnitTest --console=plain) || return $?
  # Keep the JUnit XML with the other reports, and refuse an empty run.
  local out="$GATE_REPORT_DIR/kotlin-junit" n=0 f
  mkdir -p "$out"
  for f in "$GATE_ROOT"/"$APP"/build/star_sphere_assistant/test-results/testDebugUnitTest/*.xml; do
    [ -f "$f" ] || continue
    cp "$f" "$out/"
    n=$((n + $(sed -n 's/.*<testsuite [^>]*tests="\([0-9]*\)".*/\1/p' "$f" | head -n 1)))
  done
  echo "-- Kotlin unit tests reported: $n"
  if [ "$n" -eq 0 ]; then echo "No Kotlin unit test result was found." >&2; return 1; fi
}
if [ -x "$APP/android/gradlew" ] && [ -f "$APP/android/local.properties" ]; then
  stage "android: Kotlin unit tests" kotlin_tests
  # AUTH-12: which release builds Gradle refuses (dry runs, nothing built).
  stage "android: build rules (dev tools never in a store build)" ./tool/check_android_build_rules.sh
else
  echo
  echo "== android: Kotlin unit tests"
  echo "-- FAIL: not run, the debug APK stage did not produce android/gradlew"
  gate_record FAIL "android: Kotlin unit tests" 0 "not run: the debug APK stage did not produce android/gradlew"
fi

gate_summary "ci" || exit 1
echo "CI PASSED"
