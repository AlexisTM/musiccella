#!/usr/bin/env bash
# Builds the multi-pitch step for arm64 (GCC and Clang, static) and checks it against test/fixtures/mpe under
# qemu-aarch64: NEON fp32 to 1e-3, NEON fp16 reported (its rounding alone moves logits past 1e-3), and a
# session handed from one backend to the CPU step mid-stream.
# Needs aarch64-linux-gnu-gcc; fetches qemu-user into .dart_tool/qemu when qemu-aarch64 is not on PATH.
set -euo pipefail
pkg="$(cd "$(dirname "$0")/.." && pwd)"
out="$pkg/.dart_tool/arm64_parity"
mkdir -p "$out"
qemu="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
if [ -z "$qemu" ]; then
  qemu="$pkg/.dart_tool/qemu/usr/bin/qemu-aarch64"
  if [ ! -x "$qemu" ]; then
    mkdir -p "$pkg/.dart_tool/qemu"
    (cd "$pkg/.dart_tool/qemu" && apt-get download qemu-user >/dev/null && dpkg -x qemu-user_*.deb . && rm qemu-user_*.deb)
  fi
fi
lib=("$pkg/src/mpe.c" "$pkg/src/mpe_cpu.c" "$pkg/src/spectrum.c" "$pkg/src/third_party/pffft/pffft.c"
  "$pkg/src/third_party/pffft/pffft_common.c")
sources=("$pkg/test/native/mpe_parity.c" "${lib[@]}")
aarch64-linux-gnu-gcc -O3 -static -D_GNU_SOURCE -I"$pkg/src" -I"$pkg/src/third_party/pffft" -o "$out/mpe_parity_gcc" "${sources[@]}" -lm
aarch64-linux-gnu-gcc -O3 -static -D_GNU_SOURCE -I"$pkg/src" -I"$pkg/src/third_party/pffft" -o "$out/mpe_handover" \
  "$pkg/test/native/mpe_handover.c" "${lib[@]}" -lm
builds=(gcc)
if command -v clang >/dev/null; then
  gcc_dir="$(dirname "$(aarch64-linux-gnu-gcc -print-libgcc-file-name)")"
  clang --target=aarch64-linux-gnu -O3 -static -D_GNU_SOURCE -fuse-ld=lld -B"$gcc_dir" -L"$gcc_dir" \
    -I"$pkg/src" -I"$pkg/src/third_party/pffft" -o "$out/mpe_parity_clang" "${sources[@]}" -lm 2>/dev/null && builds+=(clang)
fi
status=0
for b in "${builds[@]}"; do
  echo "== $b"
  "$qemu" -cpu max "$out/mpe_parity_$b" "$pkg" 0 || status=1
  MPE_TOLERANCE=0.05 "$qemu" -cpu max "$out/mpe_parity_$b" "$pkg" 1 || status=1
  # Without fp16 in the core the fp16 backend must refuse, leaving the CPU step.
  if "$qemu" -cpu cortex-a53 "$out/mpe_parity_$b" "$pkg" 1 >/dev/null 2>&1; then status=1; fi
  MPE_TOLERANCE=0.05 MPE_BUDGET_US=1 "$qemu" -cpu max "$out/mpe_parity_$b" "$pkg" 1 || status=1
done
echo "== handover"
"$qemu" -cpu max "$out/mpe_handover" "$pkg" 0 || status=1
"$qemu" -cpu max "$out/mpe_handover" "$pkg" 1 || status=1
exit $status
