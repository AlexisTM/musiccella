#!/usr/bin/env bash
# Fetches LiteRT and its GPU delegate into third_party/litert/<abi>, which ships with the multi-pitch model
# (app/android/mpe, or the base of a plain APK). With --qnn also Qualcomm's QNN delegate and runtime, about
# 300 MB, into third_party/litert-qnn/<abi> for the optional app/android/mpe_npu_qualcomm download. Without them the
# network runs on the CPU step alone.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)/third_party"
google=https://dl.google.com/android/maven2/com/google/ai/edge/litert
central=https://repo1.maven.org/maven2/com/qualcomm/qti
aars=(
  "litert $google/litert/1.4.1/litert-1.4.1.aar 815ef39f7d40f579adda1c7bcb7ce090685fb286777ffd8283f33202f67da1b4"
  "litert $google/litert-gpu/1.4.1/litert-gpu-1.4.1.aar 17df4a430e5bf38028239222426e40fbb841361dead7c5b22dcb349d2b9d73bb"
)
if [ "${1:-}" = "--qnn" ]; then
  aars+=(
    "litert-qnn $central/qnn-litert-delegate/2.53.0/qnn-litert-delegate-2.53.0.aar 5e44894caa6d694893dc8c5019b71379dce064e7b6705a47f8d9c40ada581b85"
    "litert-qnn $central/qnn-runtime/2.53.0/qnn-runtime-2.53.0.aar 19145be81c2a0d9d067a8b9570dbda29686946757f482337cff25fd8126bccb7"
  )
fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
for entry in "${aars[@]}"; do
  read -r dir url sha <<<"$entry"
  aar="$tmp/$(basename "$url")"
  curl -fL --retry 3 -o "$aar" "$url"
  echo "$sha  $aar" | sha256sum -c -
  unzip -q -o "$aar" 'jni/*' -d "$tmp/$dir"
done
for dir in litert litert-qnn; do
  [ -d "$tmp/$dir/jni" ] || continue
  for abi in "$tmp/$dir"/jni/*/; do
    name="$(basename "$abi")"
    mkdir -p "$root/$dir/$name"
    cp "$abi"*.so "$root/$dir/$name/"
  done
  echo "$dir ready in $root/$dir: $(ls "$root/$dir" | tr '\n' ' ')"
done
# The JNI glue is for Java callers; QNN's GPU and old DSP backends go unused, the network runs on the HTP.
rm -f "$root"/litert-qnn/*/libqnn_delegate_jni.so "$root"/litert-qnn/*/libQnnGpu.so "$root"/litert-qnn/*/libQnnDsp*.so
