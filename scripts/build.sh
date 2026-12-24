#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
    identity="$(printf '%s\n' "$identities" | awk '/"Apple Development:/ && !found {print $2; found=1}')"
    identity="${identity:--}"
fi
app="$PWD/dist/Sotto.app"
if [[ "${1:-}" == "--screenshots" ]]; then
    app="$PWD/.build/Preview.app"
    identity="-"
    swift build -c release --arch arm64 --product Sotto -Xswiftc -DSCREENSHOTS
else
    swift build -c release --arch arm64
fi
bin="$(swift build -c release --arch arm64 --show-bin-path)"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
mkdir -p "$app/Contents/Resources/Sounds"
cp Resources/Sounds/{start,stop,paste}.wav "$app/Contents/Resources/Sounds/"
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
echo "$app"
if [[ "${1:-}" == "--screenshots" ]]; then
    mkdir -p .build/screenshots
    "$app/Contents/MacOS/Sotto" --screenshots "$PWD/.build/screenshots"
fi
