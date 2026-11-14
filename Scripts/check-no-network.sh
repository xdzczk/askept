#!/bin/sh
# Fails if the app or the packages import a network client.
# V1 makes no network connection. The macOS sandbox also ships without the
# outgoing-network entitlement.
set -eu

cd "$(dirname "$0")/.."

if grep -R -n -E 'import Network|URLSession|NWConnection' \
  --include='*.swift' Packages App; then
  echo "check-no-network: a network client is imported" >&2
  exit 1
fi

if grep -n 'com.apple.security.network' App/AsKept/AsKept.entitlements; then
  echo "check-no-network: the sandbox allows a network connection" >&2
  exit 1
fi

echo "no-network-ok"
