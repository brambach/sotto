#!/bin/bash
# Exercise the real replacement checks with temporary bundles. Leave /Applications alone.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/sotto-test.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
swiftc scripts/Install.swift -o "$work/install"
target="$work/installed.app"
stage="$work/new.app"
ditto dist/Sotto.app "$target"
ditto dist/Sotto.app "$stage"

reject() {
    local output
    if output=$("$work/install" "$stage" "$target" 2>&1) || [[ "$output" != *"$1"* ]]; then
        echo "Expected '$1', got '$output'" >&2
        exit 1
    fi
    diff -qr dist/Sotto.app "$target"
    echo "$output"
}

# Give a valid ad hoc build a different ID, then restore the ID and change only the signer.
info="$stage/Contents/Info.plist"
identifier=$(plutil -extract CFBundleIdentifier raw "$info")
plutil -replace CFBundleIdentifier -string "$identifier.Other" "$info"
codesign --force --sign - "$stage"
reject "differs from"
plutil -replace CFBundleIdentifier -string "$identifier" "$info"
codesign --force --sign - "$stage"
if ! codesign -dv "$target" 2>&1 | grep -q 'Signature=adhoc'; then
    reject "signature changed"
fi
plutil -replace LSMinimumSystemVersion -string 999.0 "$info"
codesign --force --sign - "$stage"
reject "requires macOS 999.0"
