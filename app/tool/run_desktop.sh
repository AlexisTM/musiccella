#!/usr/bin/env bash
# Runs the app on the Linux desktop sized and behaving like a phone, tablet or TV,
# with hot reload. Extra arguments go to `flutter run`.
set -euo pipefail
form="${1:-tablet}"
shift || true
case "$form" in
  phone) size=915x412 ;;
  tablet) size=1280x800 ;;
  tv) size=960x540 ;;
  *) echo "usage: $0 phone|tablet|tv [flutter run args]" >&2; exit 2 ;;
esac
cd "$(dirname "$0")/.."
PIANO_WINDOW="$size" exec flutter run -d linux --dart-define=FORM_FACTOR="$form" "$@"
