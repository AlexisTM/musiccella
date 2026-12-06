#!/usr/bin/env bash
# Drives the real desktop app as a phone, tablet and TV, and saves a PNG of
# each screen to build/screens. Pass form factors to run only some.
set -euo pipefail
cd "$(dirname "$0")/.."
forms=("$@")
[ ${#forms[@]} -eq 0 ] && forms=(phone tablet tv)
for form in "${forms[@]}"; do
  case "$form" in
    phone) size=915x412 ;;
    tablet) size=1280x800 ;;
    tv) size=960x540 ;;
    *) echo "unknown form factor: $form" >&2; exit 2 ;;
  esac
  PIANO_WINDOW="$size" flutter test integration_test -d linux --dart-define=FORM_FACTOR="$form"
done
echo "Screens in $(pwd)/build/screens"
