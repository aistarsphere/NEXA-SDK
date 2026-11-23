#!/usr/bin/env bash
# DEVELOPMENT ONLY. Echo-cancellation device test (tests A–I of
# docs/voice/AUDIO_AEC_INVESTIGATION_2026-11-23.md, section "Test protocol").
#
#   apps/nexa_example/tool/aec_device_test.sh <device-label> [serial]
#
# What it does
# * Gate: before installing it checks `dumpsys audio` and continues only
#   when the phone is idle (Actual mode = MODE_NORMAL, no mode owner). It
#   never uninstalls, never force-stops, and never touches a phone in a call.
# * Builds a debug APK with 250 ms WebRTC stats sampling
#   (NEXA_STATS_INTERVAL_MS=250) and installs it (`adb install -r`).
# * Guides the operator through tests A–I. "User speech" is played from
#   this Mac's speaker with the built-in Arabic TTS voice (`say -v Majed`),
#   NOT a human. Every cue is time-stamped (UTC) in cues.tsv.
# * Samples CPU / memory / temperature / battery of the app every 10 s
#   (numbers only) into perf.tsv.
# * Pulls the QA records and writes echo reports (numbers only) to
#   docs/qa/evidence/2026-11-23/audio-aec/<device-label>/.
#
# Nothing here records audio. The phone's microphone audio never leaves the
# app except as the normal call; the reports contain levels, counters and
# voice session ids only.
set -u

LABEL="${1:?usage: aec_device_test.sh <device-label> [serial]}"
SERIAL="${2:-}"
ADB=(adb)
[ -n "$SERIAL" ] && ADB=(adb -s "$SERIAL")
PKG=com.nexa.nexa_example
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
APP="$ROOT/apps/nexa_example"
OUT="$ROOT/docs/qa/evidence/2026-11-23/audio-aec/$LABEL"
mkdir -p "$OUT"
CUES="$OUT/cues.tsv"
PERF="$OUT/perf.tsv"
[ -f "$CUES" ] || printf 'utc\ttest\tcue\n' >"$CUES"

now() { python3 -c 'import datetime as d; print(d.datetime.now(d.timezone.utc).isoformat(timespec="milliseconds"))'; }
cue() { printf '%s\t%s\t%s\n' "$(now)" "$1" "$2" >>"$CUES"; echo "[$(now)] $1: $2"; }
say_ar() { cue "$1" "tts:$2"; say -v Majed "$2"; }
pause() { read -r -p "$1 — press Enter when done… " _; }

phone_idle() {
  local d
  d="$("${ADB[@]}" shell dumpsys audio 2>/dev/null)"
  if ! printf '%s' "$d" | grep -q 'Actual mode = MODE_NORMAL'; then
    return 1
  fi
  # "Mode owner:" must be empty (nothing after the colon on that line).
  if printf '%s' "$d" | grep -E 'Mode owner:' | grep -qvE 'Mode owner:[[:space:]]*$'; then
    return 1
  fi
  return 0
}

# ---------------------------------------------------------------- install
if ! "${ADB[@]}" get-state >/dev/null 2>&1; then
  echo "BLOCKED: no Android device connected (adb devices is empty)." >&2
  exit 2
fi
"${ADB[@]}" shell getprop ro.product.manufacturer >"$OUT/device.txt"
"${ADB[@]}" shell getprop ro.product.model >>"$OUT/device.txt"
"${ADB[@]}" shell getprop ro.build.version.release >>"$OUT/device.txt"

if [ "${SKIP_INSTALL:-0}" != "1" ]; then
  (cd "$APP" && flutter build apk --debug \
    --dart-define-from-file="$HOME/.nexa/nexa_dev.json" \
    --dart-define=NEXA_STATS_INTERVAL_MS=250) || exit 1
  if phone_idle; then
    "${ADB[@]}" install -r "$APP/build/app/outputs/flutter-apk/app-debug.apk" || exit 1
  else
    echo "STOP: the phone is not idle (call or audio mode owner). Not installing." >&2
    exit 3
  fi
fi

# ------------------------------------------------------------ perf sampler
perf_loop() {
  printf 'utc\tcpu_pct\trss_kb\tbattery_temp_dC\tbattery_level\tthermal_status\n' >>"$PERF"
  while true; do
    local pid cpu rss temp level thermal
    pid="$("${ADB[@]}" shell pidof "$PKG" 2>/dev/null | tr -d '\r')"
    if [ -n "$pid" ]; then
      cpu="$("${ADB[@]}" shell top -b -n 1 -p "$pid" 2>/dev/null | awk -v p="$pid" '$1==p {print $9}' | tr -d '\r')"
      rss="$("${ADB[@]}" shell dumpsys meminfo "$PKG" 2>/dev/null | awk '/TOTAL RSS:/ {print $3; exit} /TOTAL PSS:/ {print $3; exit}' | tr -d '\r')"
    fi
    temp="$("${ADB[@]}" shell dumpsys battery 2>/dev/null | awk '/temperature:/ {print $2}' | tr -d '\r')"
    level="$("${ADB[@]}" shell dumpsys battery 2>/dev/null | awk '/level:/ {print $2}' | tr -d '\r')"
    thermal="$("${ADB[@]}" shell dumpsys thermalservice 2>/dev/null | awk -F': ' '/Thermal Status/ {print $2; exit}' | tr -d '\r')"
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(now)" "${cpu:-NA}" "${rss:-NA}" "${temp:-NA}" "${level:-NA}" "${thermal:-NA}" >>"$PERF"
    sleep 10
  done
}
perf_loop &
PERF_PID=$!
trap 'kill $PERF_PID 2>/dev/null' EXIT

set_volume() { # voice-call stream (0) index
  "${ADB[@]}" shell cmd media_session volume --stream 0 --set "$1" >/dev/null 2>&1 \
    && cue "$2" "voice_call_volume=$1"
}
max_vol="$("${ADB[@]}" shell cmd media_session volume --stream 0 --get 2>/dev/null | sed -n 's/.*\[\([0-9]*\)\.\.\([0-9]*\)\].*/\2/p' | tr -d '\r')"
max_vol="${max_vol:-7}"
low=$(( max_vol / 3 )); [ "$low" -lt 1 ] && low=1
med=$(( (max_vol * 2) / 3 ))
high=$max_vol

ask_story() { say_ar "$1" "احكي لي قصة طويلة عن البحر والصيادين، بالتفصيل"; }

run_config() { # $1 = config label shown in the debug panel
  local C="$1"
  echo
  echo "=== Configuration: $C ==="
  pause "On the phone: start a call (speaker). In the debug panel tap [ switch echo canceller ] until 'processing choice: $C'"
  cue "$C" "config_selected"

  # A + B: agent speaks, user silent, three volumes.
  for v in "$low" "$med" "$high"; do
    set_volume "$v" "A/$C"
    ask_story "A/$C/vol$v"
    cue "A/$C/vol$v" "silent_window_start"
    sleep 45
    cue "A/$C/vol$v" "silent_window_end"
  done
  set_volume "$med" "C/$C"

  # C: double talk (long TTS sentence while the agent speaks).
  ask_story "C/$C"; sleep 8
  say_ar "C/$C" "أنا أتكلم الآن في نفس الوقت مع المساعد لأختبر الكلام المتداخل بشكل واضح ومستمر"
  sleep 15

  # D: short interruptions.
  for w in "لا" "وقف" "مو هذا قصدي"; do
    ask_story "D/$C"; sleep 8
    say_ar "D/$C" "$w"
    sleep 10
  done

  # E: backchannels (ideally not an interruption; server policy).
  ask_story "E/$C"; sleep 8
  for w in "إي" "تمام" "ممم"; do
    say_ar "E/$C" "$w"; sleep 4
  done
  sleep 10

  # F: background noise (synthetic pink-ish noise, no recording).
  if [ -f "$OUT/../noise.wav" ]; then
    ask_story "F/$C"; sleep 5
    cue "F/$C" "noise_start"; afplay -v 0.3 "$OUT/../noise.wav" & NP=$!
    sleep 30; kill $NP 2>/dev/null; cue "F/$C" "noise_end"
  fi
  pause "End the call on the phone"
  cue "$C" "call_ended"
}

if [ ! -f "$OUT/../noise.wav" ]; then
  python3 - "$OUT/../noise.wav" <<'PY'
import sys, wave, random, struct
r = random.Random(1); n = 16000 * 30; b = [0.0] * 7; out = []
for _ in range(n):
    w = r.uniform(-1, 1)
    b[0] = 0.99886*b[0] + w*0.0555179; b[1] = 0.99332*b[1] + w*0.0750759
    b[2] = 0.96900*b[2] + w*0.1538520; b[3] = 0.86650*b[3] + w*0.3104856
    b[4] = 0.55000*b[4] + w*0.5329522; b[5] = -0.7616*b[5] - w*0.0168980
    p = sum(b[:6]) + b[6] + w*0.5362; b[6] = w*0.115926
    out.append(int(max(-1, min(1, p*0.11)) * 32767))
with wave.open(sys.argv[1], 'wb') as f:
    f.setnchannels(1); f.setsampwidth(2); f.setframerate(16000)
    f.writeframes(struct.pack('<%dh' % n, *out))
PY
fi

# Configurations, in the debug panel's wording; comma-separated override,
# e.g. CONFIGS="policy (default),software,platform".
IFS=',' read -r -a CONFIG_LIST <<<"${CONFIGS:-policy (default),software}"
for config in "${CONFIG_LIST[@]}"; do run_config "$config"; done

# G + H: routes and route switches (manual hardware).
pause "G: repeat one 'A' window on earpiece, then wired and Bluetooth headsets if available (tap the route in the app)"
cue "G" "routes_done"
pause "H: while the agent speaks, plug/unplug the headset and switch speaker<->earpiece twice"
cue "H" "route_switch_done"
# I: lifecycle.
pause "I: 5x start/stop, 5x mute/unmute during agent speech, 1x airplane-mode toggle (reconnect)"
cue "I" "lifecycle_done"

# ---------------------------------------------------------------- reports
(cd "$APP" && dart run tool/qa.dart pull ${SERIAL:+--device "$SERIAL"}) || true
for id in $(cd "$APP" && dart run tool/qa.dart list 2>/dev/null | awk '/voice/ {print $1}' | head -20); do
  (cd "$APP" && dart run tool/qa.dart report "$id" --json) >"$OUT/report_$id.json" 2>/dev/null || true
done
echo "Evidence: $OUT"
