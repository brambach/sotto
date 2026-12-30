#!/bin/bash
set -euo pipefail

fail() {
    printf 'Sotto: %s\n' "$*" >&2
    exit 1
}

scripts=$(cd "$(dirname "$0")" && pwd -P)
if [[ "${1:-}" == "--source" && $# == 2 ]]; then
    cd -- "$2"
    shift 2
else
    cd "$scripts/.."
fi
if (( $# )) && [[ "$1" != "--screenshots" || $# -gt 2 || ( $# == 2 && "$2" != "--matrix" ) ]]; then
    fail "Usage: ./scripts/build.sh [--screenshots [--matrix] | --source checkout]"
fi

source "$scripts/signing.sh"
output="$PWD/dist/Sotto.app"
if [[ "${1:-}" == "--screenshots" ]]; then
    output="$PWD/.build/Preview.app"
    swift build -c release --arch arm64 --product Sotto -Xswiftc -DSCREENSHOTS
else
    swift build -c release --arch arm64
fi
bin="$(swift build -c release --arch arm64 --show-bin-path)"
# Start clean so a previous branch can’t leave signed resources in this build.
mkdir -p "$(dirname "$output")"
stage=$(mktemp -d "$(dirname "$output")/.sotto.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
app="$stage/$(basename "$output")"
mkdir -p "$app/Contents/"{MacOS,Resources}
plutil -replace CFBundleIdentifier -string "$bundle_id" -o "$app/Contents/Info.plist" Resources/Info.plist
cp Resources/AppIcon.icns "$app/Contents/Resources/"
if [[ -d Resources/Sounds ]]; then
    mkdir -p "$app/Contents/Resources/Sounds"
    cp Resources/Sounds/{start,stop,paste}.wav "$app/Contents/Resources/Sounds/"
fi
cp -Rf Resources/Licenses "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/"
cp "$bin/Sotto" "$app/Contents/MacOS/"
if [[ "${1:-}" != "--screenshots" ]]; then
    mkdir -p "$app/Contents/Helpers"
    cp "$bin/SottoEngine" "$app/Contents/Helpers/"
    codesign --force --timestamp=none --sign "$identity" "$app/Contents/Helpers/SottoEngine"
fi
codesign --force --timestamp=none --sign "$identity" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
if [[ -e "$output" || -L "$output" ]]; then
    mv "$output" "$stage/previous"
fi
mv "$app" "$output"
echo "$output"
if [[ "${1:-}" == "--screenshots" ]]; then
    root="$PWD/.build/screenshots"
    if [[ "${2:-}" == "--matrix" ]]; then
        for scheme in light dark; do
            for style in system clear tinted dark; do
                folder="$root/$scheme/$style"
                mkdir -p "$folder"
                echo "Rendering $scheme / $style"
                SOTTO_SCHEME="$scheme" SOTTO_GLASS="$style" "$output/Contents/MacOS/Sotto" --screenshots "$folder"
            done
        done
    else
        mkdir -p "$root"
        "$output/Contents/MacOS/Sotto" --screenshots "$root"
    fi
fi
