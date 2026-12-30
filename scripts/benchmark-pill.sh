#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bench="$(mktemp -d)"
trap 'rm -rf "$bench"' EXIT
git show c707212:Sources/Sotto/Pill.swift > "$bench/OldPill.swift"
swiftc -O -parse-as-library "$bench/OldPill.swift" scripts/PillBench.swift -o "$bench/before"
swiftc -O -parse-as-library Sources/Sotto/Appearance.swift Sources/Sotto/Pill.swift scripts/PillBench.swift -o "$bench/after"
for version in before after after before before after after before before after; do
    echo "$version"
    /usr/bin/time -l "$bench/$version" 2>&1 | grep -E 'CPU seconds|maximum resident'
done
