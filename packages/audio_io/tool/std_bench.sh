#!/usr/bin/env bash
# Native cost of the standard mic detector (test/native/std_bench.c) on this machine and, when one is
# connected, on an Android device over adb (arm64, NEON), alone and with the app's own sound as reference.
#   tool/std_bench.sh [seconds of audio, default 60]
set -euo pipefail
cd "$(dirname "$0")/.."
seconds="${1:-60}"
src=(test/native/std_bench.c src/dsp.c src/third_party/pffft/pffft.c src/third_party/pffft/pffft_common.c)
inc=(-Isrc -Isrc/third_party/pffft)
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
cc -std=gnu11 -O3 -fno-math-errno "${inc[@]}" "${src[@]}" -lm -o "$out/std_bench"
echo "== $(uname -m) host"
"$out/std_bench" "$seconds"
echo "-- with reference"
"$out/std_bench" "$seconds" ref
if adb get-state >/dev/null 2>&1; then
  ndk="$(ls -d "${ANDROID_NDK_HOME:-$HOME/.android/ndk}"/* 2>/dev/null | sort -V | tail -1)"
  "$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang" -O3 -fno-math-errno "${inc[@]}" "${src[@]}" -lm -o "$out/std_bench_arm64"
  adb push "$out/std_bench_arm64" /data/local/tmp/std_bench >/dev/null
  echo "== $(adb shell getprop ro.product.model | tr -d '\r') arm64"
  adb shell /data/local/tmp/std_bench "$seconds"
  echo "-- with reference"
  adb shell /data/local/tmp/std_bench "$seconds" ref
  adb shell rm /data/local/tmp/std_bench
fi
