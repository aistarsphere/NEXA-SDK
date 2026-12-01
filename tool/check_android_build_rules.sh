#!/usr/bin/env bash
# Truth table of the AMEER Android build rules (AUTH-12), as Gradle dry runs:
# which builds are refused, for this machine's key state (with or without
# apps/ameer-assistance-app/android/key.properties).
#
#   NEXA_DEBUG_SIGN (unset / 1) x NEXA_DEV_TOOLS (off / true)
#     x debug APK / release APK / release app bundle
#
# Nothing is built (`gradlew --dry-run`); the rules run when the task graph
# is ready. Needs android/gradlew and local.properties, which any
# `flutter build apk` creates. Run it once without and once with a key to
# cover the whole table.
#
#   tool/check_android_build_rules.sh
set -uo pipefail
cd "$(dirname "$0")/../apps/ameer-assistance-app/android"
if [ ! -x ./gradlew ]; then
  echo "ERROR: android/gradlew is missing; run a 'flutter build apk' once first." >&2
  exit 2
fi
if [ -f key.properties ]; then key=yes; else key=no; fi
# base64 of "NEXA_LANGUAGE=ar" and of "NEXA_DEV_TOOLS=true"
other=$(printf 'NEXA_LANGUAGE=ar' | base64)
dev=$(printf 'NEXA_DEV_TOOLS=true' | base64)

# The rule, written out independently of build.gradle.kts.
expected() { # debug_sign dev_tools kind
  local sign=$1 tools=$2 kind=$3
  [ "$kind" = debug ] && { echo allowed; return; }
  [ "$tools" = yes ] && [ "$kind" = bundle ] && { echo refused; return; }
  if [ "$sign" = yes ]; then echo allowed; return; fi
  [ "$key" = no ] && { echo refused; return; }
  [ "$tools" = yes ] && { echo refused; return; }
  echo allowed
}

fail=0
printf '%-4s %-11s %-9s %-7s %-8s %-8s %s\n' key debug_sign dev_tools kind expected actual result
for sign in no yes; do
  for tools in no yes; do
    for kind in debug apk bundle; do
      case $kind in
        debug) task=assembleDebug ;;
        apk) task=assembleRelease ;;
        bundle) task=bundleRelease ;;
      esac
      defines=$other
      [ "$tools" = yes ] && defines="$other,$dev"
      if [ "$sign" = yes ]; then
        out=$(NEXA_DEBUG_SIGN=1 ./gradlew -q --dry-run ":app:$task" "-Pdart-defines=$defines" 2>&1)
      else
        out=$(env -u NEXA_DEBUG_SIGN ./gradlew -q --dry-run ":app:$task" "-Pdart-defines=$defines" 2>&1)
      fi
      code=$?
      if [ $code -eq 0 ]; then
        actual=allowed
      elif printf '%s' "$out" | grep -q -e 'NEXA_DEV_TOOLS=true is for internal QA builds only' -e 'Release signing is not configured'; then
        actual=refused
      else
        actual=error
        printf '%s\n' "$out" | tail -20 >&2
      fi
      want=$(expected $sign $tools $kind)
      if [ "$actual" = "$want" ]; then result=PASS; else result=FAIL; fail=1; fi
      printf '%-4s %-11s %-9s %-7s %-8s %-8s %s\n' $key $sign $tools $kind "$want" "$actual" $result
    done
  done
done
[ $fail -eq 0 ] && echo "ALL ROWS PASS (key.properties: $key)" || { echo "SOME ROWS FAILED" >&2; exit 1; }
