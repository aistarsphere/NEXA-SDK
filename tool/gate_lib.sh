#!/usr/bin/env bash
# Shared by tool/check.sh and tool/ci.sh (sourced, not run).
#
# Every stage runs even when an earlier one failed; the result of each is
# written to $GATE_REPORT_DIR/summary.tsv and printed as a PASS/FAIL table at
# the end, and the script exits 1 when any stage failed. Each stage's full
# output is kept in $GATE_REPORT_DIR/<stage>.log (CI uploads the directory).
#
# Written for bash 3.2 (macOS) and bash 5 (CI): no associative arrays and no
# empty-array expansion. `set -e` is not relied on inside a stage: a stage is
# one command, and its exit status is read explicitly.

GATE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

gate_init() {
  if [ -n "${GATE_NESTED:-}" ]; then return 0; fi # ci.sh already did it
  GATE_REPORT_DIR="${GATE_REPORT_DIR:-$GATE_ROOT/build/ci-reports}"
  rm -rf "$GATE_REPORT_DIR"
  mkdir -p "$GATE_REPORT_DIR"
  : >"$GATE_REPORT_DIR/summary.tsv"
  GATE_STARTED=$SECONDS
  export GATE_REPORT_DIR
}

# stage_slug "dart test: packages/foo" -> dart-test-packages-foo
stage_slug() { printf '%s' "$1" | tr -c 'A-Za-z0-9_.' '-' | tr -s '-' | sed 's/^-//; s/-$//'; }

gate_record() { # status name seconds note
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >>"$GATE_REPORT_DIR/summary.tsv"
}

# stage <name> <command> [args...]
# Runs the command, shows its output and keeps it in a log. Never stops the
# script: the status is recorded for the summary.
stage() {
  local name="$1"; shift
  local log; log="$GATE_REPORT_DIR/$(stage_slug "$name").log"
  local started=$SECONDS rc=0
  echo
  echo "== $name"
  # pipefail: the status is the command's, not tee's.
  "$@" 2>&1 | tee "$log" || rc=$?
  local took=$((SECONDS - started))
  if [ "$rc" -eq 0 ]; then
    gate_record PASS "$name" "$took" ""
    echo "-- PASS: $name (${took}s)"
  else
    gate_record FAIL "$name" "$took" "exit $rc"
    echo "-- FAIL: $name (exit $rc, ${took}s)"
    if [ "${GITHUB_ACTIONS:-}" = "true" ]; then echo "::error title=gate::$name failed (exit $rc)"; fi
  fi
  return 0
}

# json_count <file> <pattern>... : testDone events of visible tests matching all patterns.
json_count() {
  local file="$1"; shift
  local data
  data=$(grep '"type":"testDone"' "$file" 2>/dev/null | grep '"hidden":false' || true)
  local p
  for p in "$@"; do data=$(printf '%s\n' "$data" | grep "$p" || true); done
  if [ -z "$data" ]; then printf '0'; else printf '%s\n' "$data" | wc -l | tr -d ' '; fi
}

# test_stage <dart|flutter> <package dir>
# Runs the package's tests with a JSON file report next to the console output.
# Fails when the runner fails, when the report is incomplete, or when no test
# actually ran (a package whose tests silently disappeared must not pass).
test_stage() {
  local runner="$1" pkg="$2"
  local name="$runner test: $pkg"
  local json; json="$GATE_REPORT_DIR/$(stage_slug "$name").json"
  rm -f "$json"
  stage "$name" run_tests "$runner" "$pkg" "$json"
}

run_tests() {
  local runner="$1" pkg="$2" json="$3" rc=0
  # GitHub's reporter groups output and annotates failures; `expanded` prints
  # one line per test, which reads well in a plain log.
  local reporter=expanded
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then reporter=github; fi
  (cd "$GATE_ROOT/$pkg" && "$runner" test --reporter="$reporter" --file-reporter="json:$json") || rc=$?
  local total=0 skipped=0 failed=0
  if [ -f "$json" ]; then
    total=$(json_count "$json")
    skipped=$(json_count "$json" '"skipped":true')
    failed=$((total - $(json_count "$json" '"result":"success"')))
  fi
  local ran=$((total - skipped))
  echo "-- $pkg: $ran ran, $failed failed, $skipped skipped"
  printf '%s\t%s\t%s\t%s\n' "$pkg" "$ran" "$failed" "$skipped" >>"$GATE_REPORT_DIR/tests.tsv"
  if [ "$rc" -ne 0 ]; then return "$rc"; fi
  if [ ! -f "$json" ] || ! grep -q '"type":"done"' "$json"; then
    echo "The test runner exited 0 without a complete report ($json)." >&2
    return 1
  fi
  if [ "$ran" -eq 0 ]; then
    echo "No test ran in $pkg (found $total, skipped $skipped): refusing to call that a pass." >&2
    return 1
  fi
  return 0
}

# Prints the table and returns 1 when any stage failed.
gate_summary() {
  local title="$1" failed=0 status name took note
  local total_tests=0 total_skipped=0 skip_detail="" pkg ran skip
  if [ -f "$GATE_REPORT_DIR/tests.tsv" ]; then
    while IFS=$'\t' read -r pkg ran _ skip; do
      total_tests=$((total_tests + ran))
      total_skipped=$((total_skipped + skip))
      if [ "$skip" -gt 0 ]; then skip_detail="$skip_detail${skip_detail:+, }$pkg $skip"; fi
    done <"$GATE_REPORT_DIR/tests.tsv"
  fi
  {
    echo
    echo "================ $title: summary ================"
    while IFS=$'\t' read -r status name took note; do
      printf '%-4s  %5ss  %s%s\n' "$status" "$took" "$name" "${note:+  [$note]}"
      if [ "$status" != "PASS" ]; then failed=$((failed + 1)); fi
    done <"$GATE_REPORT_DIR/summary.tsv"
    echo "Dart/Flutter tests run: $total_tests"
    echo "SKIPPED TESTS: $total_skipped${skip_detail:+ ($skip_detail)}"
    echo "Total time: $((SECONDS - ${GATE_STARTED:-0}))s; logs and reports: $GATE_REPORT_DIR"
    if [ "$failed" -eq 0 ]; then
      echo "RESULT: PASS"
    else
      echo "RESULT: FAIL ($failed stage(s) failed):"
      grep -v '^PASS' "$GATE_REPORT_DIR/summary.tsv" | while IFS=$'\t' read -r status name took note; do
        echo "  - $name${note:+ [$note]}"
      done
    fi
  } | tee "$GATE_REPORT_DIR/summary.txt"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { echo '```'; cat "$GATE_REPORT_DIR/summary.txt"; echo '```'; } >>"$GITHUB_STEP_SUMMARY"
  fi
  if grep -q -v '^PASS' "$GATE_REPORT_DIR/summary.tsv"; then return 1; fi
  if [ ! -s "$GATE_REPORT_DIR/summary.tsv" ]; then echo "No stage ran." >&2; return 1; fi
  return 0
}

# all_tested <pkg>... : fails when a package with a test/ folder is missing
# from the list (it would otherwise never be tested and nobody would notice).
all_tested() {
  local missing=0 dir pkg found
  for dir in "$GATE_ROOT"/packages/*/test "$GATE_ROOT"/tools/*/test "$GATE_ROOT"/apps/*/test; do
    [ -d "$dir" ] || continue
    dir="${dir%/test}"; dir="${dir#"$GATE_ROOT"/}"
    found=0
    for pkg in "$@"; do if [ "$pkg" = "$dir" ]; then found=1; fi; done
    if [ "$found" -eq 0 ]; then echo "Not in tool/check.sh: $dir" >&2; missing=1; fi
  done
  if [ "$missing" -eq 0 ]; then echo "every package with a test/ folder is listed ($# packages)"; fi
  return "$missing"
}
