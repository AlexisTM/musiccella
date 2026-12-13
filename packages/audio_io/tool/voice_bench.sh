#!/usr/bin/env bash
# Native cost of the built-in voices (test/native/voice_bench.c), ten notes at once, on this machine and,
# when one is connected, on an Android device over adb (arm64, NEON).
#   tool/voice_bench.sh [seconds of audio, default 20]
set -euo pipefail
cd "$(dirname "$0")/.."
seconds="${1:-20}"
src=(test/native/voice_bench.c src/pluck.c src/piano.c)
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
cc -std=gnu11 -O3 -fno-math-errno -Isrc "${src[@]}" -lm -o "$out/voice_bench"
echo "== $(uname -m) host"
"$out/voice_bench" "$seconds"
if adb get-state >/dev/null 2>&1; then
  ndk="$(ls -d "${ANDROID_NDK_HOME:-$HOME/.android/ndk}"/* 2>/dev/null | sort -V | tail -1)"
  "$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang" -O3 -fno-math-errno -Isrc "${src[@]}" -lm -o "$out/voice_bench_arm64"
  adb push "$out/voice_bench_arm64" /data/local/tmp/voice_bench >/dev/null
  echo "== $(adb shell getprop ro.product.model | tr -d '\r') arm64"
  adb shell /data/local/tmp/voice_bench "$seconds"
  adb shell rm /data/local/tmp/voice_bench
fi
