#!/bin/bash
set -euo pipefail

fail() {
    printf 'Sotto: %s\n' "$*" >&2
    exit 1
}

check_requirements() {
    [[ "$(uname -s)" == Darwin ]] || fail "Requires macOS 15.6 or later to build Sotto."
    [[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" == 1 ]] || fail "Requires Apple silicon."
    local macos major minor xcode swift_version
    macos=$(sw_vers -productVersion)
    IFS=. read -r major minor _ <<< "$macos"
    (( major > 15 || (major == 15 && minor >= 6) )) || fail "Update to macOS 15.6 or later to build Sotto."
    xcode=$(xcodebuild -version 2>/dev/null) || fail "Install Xcode 26 or later, open it once and select it in Xcode Settings > Locations."
    [[ "$xcode" =~ ^Xcode[[:space:]]+([0-9]+) && ${BASH_REMATCH[1]} -ge 26 ]] || fail "Select Xcode 26 or later."
    swift_version=$(swift --version 2>/dev/null) || fail "Select a Swift 6.2 or later toolchain in Xcode."
    [[ "$swift_version" =~ Swift[[:space:]]version[[:space:]]([0-9]+)\.([0-9]+) ]] || fail "Couldn't detect the Swift version."
    (( BASH_REMATCH[1] > 6 || (BASH_REMATCH[1] == 6 && BASH_REMATCH[2] >= 2) )) || fail "Swift 6.2 or later is required."
    git --version >/dev/null 2>&1 || fail "Install Git with the Xcode command line tools."
    [[ -w /Applications ]] || fail "Run this from a Mac account that can write to /Applications."
}

cleanup() {
    if [[ -n "${stage:-}" ]]; then rm -rf -- "$stage"; fi
    if [[ -n "${work:-}" ]]; then rm -rf -- "$work"; fi
}

main() {
    check_requirements
    local target=/Applications/Sotto.app
    stage=''
    work=$(mktemp -d "${TMPDIR:-/tmp}/sotto.XXXXXXXX")
    trap cleanup EXIT
    echo "Downloading Sotto from GitHub…"
    git clone --quiet --depth 1 --branch main https://github.com/brambach/sotto.git "$work/source"
    cd "$work/source"
    echo "Building Sotto. The first build downloads Swift packages."
    ./scripts/build.sh

    # Keep the current app running until its replacement passes verification.
    stage=$(mktemp -d /Applications/.sotto.XXXXXXXX)
    ditto dist/Sotto.app "$stage/Sotto.app"
    codesign --verify --deep --strict "$stage/Sotto.app"
    swift scripts/Install.swift "$stage/Sotto.app" "$target"
    open "$target" || fail "Installed. Open $target from Finder."
    echo "Sotto is in your menu bar. Follow setup to allow access and download Parakeet."
}

# Read the whole script before starting a piped installation.
main </dev/null
