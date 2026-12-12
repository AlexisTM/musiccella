#!/usr/bin/env bash
# Mic detection cost on the connected Android device, in profile mode: a bench of every part, then each
# detection mode sustained in real time through the app's mic pipeline with the engine playing. Reports land in build/mic_perf/.
#   tool/mic_perf.sh [minutes per sustained mode, default 10] [modes, default "idle standard ai-cpu", "" for the bench alone]
# MPE_PREF=auto|battery|<backend> calibrates the bench as that processor setting would (bench-<pref>.json).
set -euo pipefail
cd "$(dirname "$0")/.."
minutes="${1:-10}"
modes="${2-idle standard ai-cpu}"
out=build/mic_perf
mkdir -p "$out"
device="$(adb get-serialno)"
pkg=com.aukmind.musiccella
drive() {
  flutter drive --profile -d "$device" --driver=test_driver/integration_test.dart \
    --target=integration_test/mic_perf_test.dart "$@" > "$out/drive.log" 2>&1 || { tail -40 "$out/drive.log"; exit 1; }
}
timeout="$(adb shell settings get system screen_off_timeout | tr -d '\r')"
trap 'adb shell dumpsys battery reset >/dev/null; adb shell settings put system screen_off_timeout "$timeout"' EXIT
# The wake lock only keeps a lit screen on: builds between sessions must not let it go dark first.
adb shell settings put system screen_off_timeout 1800000
wake() {
  adb shell input keyevent KEYCODE_WAKEUP
  adb shell wm dismiss-keyguard
}

if [ "${SKIP_BENCH:-}" != 1 ]; then
  drive --dart-define=PERF=bench ${MPE_PREF:+--dart-define=MPE_PREF=$MPE_PREF}
  cp build/integration_response_data.json "$out/bench${MPE_PREF:+-$MPE_PREF}.json"
  echo "bench done"
fi

for mode in $modes; do
  wake
  adb shell dumpsys battery unplug
  adb shell dumpsys batterystats --reset >/dev/null
  rm -f "$out/power-$mode.txt" "$out/screen-$mode.txt"
  : > "$out/drive.log"
  (
    # The mic permission, granted to each fresh install until the session starts.
    until grep -q MIC_PERF_START "$out/drive.log" 2>/dev/null; do
      adb shell pm grant "$pkg" android.permission.RECORD_AUDIO >/dev/null 2>&1 || true
      sleep 1
    done
    wake
    # Display state every 30 s, to show the session ran lit as it does in use.
    until grep -q MIC_PERF_DONE "$out/drive.log" 2>/dev/null; do
      adb shell dumpsys power | grep -oE 'mWakefulness=[A-Za-z]+' >> "$out/screen-$mode.txt"
      sleep 30
    done
  ) &
  (
    # Android's estimate from its power profile, read while the app is still installed.
    until grep -q MIC_PERF_DONE "$out/drive.log" 2>/dev/null; do sleep 2; done
    uid="$(adb shell pm list packages -U "$pkg" | sed -n 's/.*uid://p' | tr -d '\r' | head -1)"
    adb shell dumpsys batterystats --checkin | grep -E "^9,($uid|0),l,(pwi|pws|cpu)," > "$out/power-$mode.txt"
    adb shell dumpsys power | grep -E "mWakefulness=" >> "$out/power-$mode.txt"
  ) &
  drive --dart-define=PERF=sustain --dart-define=MODE="$mode" --dart-define=MINUTES="$minutes"
  wait
  cp build/integration_response_data.json "$out/sustain-$mode.json"
  echo "$mode screen: $(sort "$out/screen-$mode.txt" | uniq -c | tr '\n' ' ')"
  adb shell dumpsys battery reset
  echo "$mode done: $(cat "$out/power-$mode.txt")"
done
