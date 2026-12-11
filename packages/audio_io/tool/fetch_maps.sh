#!/usr/bin/env bash
# Fetches the MAPS Disklavier sets for test/mic_dataset_test.dart.
# MAPS is CC BY-NC-SA (Emiya, Bertin, Badeau): for testing only, never shipped or committed.
set -euo pipefail
dir="${1:-$HOME/datasets/maps}"
mkdir -p "$dir"
cd "$dir"
base=https://zenodo.org/api/records/18160555/files
declare -A md5=(
  [ENSTDkAm]=a1c8c9945a2c605f62484b80cfa20cf4
  [ENSTDkCl]=72bbdf40eb7af69225755e165a0a0a08
)
for set in ENSTDkAm ENSTDkCl; do
  if [ ! -d "$set" ]; then
    curl -fL --retry 3 -C - -o "$set.zip" "$base/$set.zip/content"
    echo "${md5[$set]}  $set.zip" | md5sum -c -
    unzip -q "$set.zip"
    rm "$set.zip"
  fi
done
curl -fsSL -o license.txt "$base/license.txt/content"
echo "MAPS ready in $dir"
