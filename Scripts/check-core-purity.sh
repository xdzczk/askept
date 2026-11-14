#!/bin/sh
# Fails if AsKeptCore reads the clock, the device zone, the device locale,
# a random UUID, or a module it is not allowed to import.
set -eu

cd "$(dirname "$0")/.."
src="Packages/AsKeptKit/Sources/AsKeptCore"

if [ ! -d "$src" ]; then
  echo "check-core-purity: missing $src" >&2
  exit 1
fi

files=$(find "$src" -name '*.swift' -type f)
if [ -z "$files" ]; then
  echo "check-core-purity: no Swift sources in $src" >&2
  exit 1
fi

status=0
for pattern in \
  'Date()' \
  'Date.now' \
  'Calendar.current' \
  'TimeZone.current' \
  'Locale.current' \
  'UUID()' \
  'import GRDB' \
  'import SwiftUI'
do
  if printf '%s\n' "$files" | xargs grep -n -F -e "$pattern" >&2; then
    echo "check-core-purity: forbidden symbol: $pattern" >&2
    status=1
  fi
done

exit "$status"
