#!/bin/sh
# Fails if the app's own words present AsKept as one record shared across devices.
set -eu

cd "$(dirname "$0")/.."

status=0
for pattern in \
  'on all your devices' \
  'devices in sync' \
  'keeps your devices' \
  'synced across'
do
  if grep -R -n -i -F -e "$pattern" --include='*.swift' --include='*.xcstrings' App; then
    echo "check-copy: forbidden claim: $pattern" >&2
    status=1
  fi
done

if grep -R -n -i -F -e 'on all your devices' README.md; then
  echo "check-copy: the readme presents a shared record" >&2
  status=1
fi

exit "$status"
