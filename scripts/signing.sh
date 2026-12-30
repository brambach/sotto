# Sourced by build.sh after it selects the checkout to package.
config="$HOME/.config/sotto/build.plist"
bundle_id="$(plutil -extract CFBundleIdentifier raw Resources/Info.plist)"
identity=""
if [[ -e "$config" ]]; then
    echo "Using $config"
    bundle_id="$(plutil -extract BundleIdentifier raw -expect string "$config")" || fail "Check BundleIdentifier in $config."
    identity="$(plutil -extract SigningIdentity raw -expect string "$config")" || fail "Check SigningIdentity in $config."
    [[ -n "$identity" ]] || fail "Set SigningIdentity in $config."
fi
bundle_id="${SOTTO_BUNDLE_ID:-$bundle_id}"
[[ "$bundle_id" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || fail "Invalid bundle identifier: $bundle_id"
identity="${SIGN_IDENTITY:-$identity}"
if [[ -z "$identity" ]]; then
    identities="$(security find-identity -v -p codesigning)"
    identity="$(printf '%s\n' "$identities" | awk '/"Apple Development:/ {print $2}' | sort -u)"
    [[ "$identity" != *$'\n'* ]] || fail "Multiple Apple Development certificates. Set SIGN_IDENTITY to the fingerprint you use for Sotto."
    identity="${identity:--}"
fi
echo "Building $bundle_id with signing identity $identity"
if [[ "$identity" == "-" ]]; then
    echo "Ad hoc signing can require new macOS permissions after every rebuild." >&2
fi
