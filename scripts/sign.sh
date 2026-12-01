#!/usr/bin/env bash
# Ad-hoc sign a binary with the virtualization entitlement.
# Usage: scripts/sign.sh <binary> <entitlements.plist>
set -euo pipefail

bin="${1:?binary path required}"
ent="${2:?entitlements path required}"

codesign --force --sign - --entitlements "$ent" "$bin"
codesign --display --entitlements - "$bin" >/dev/null
echo "signed: $bin"
