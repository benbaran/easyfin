#!/usr/bin/env bash

# Usage: install-signing.sh ios|tvos KEYCHAIN
# Prepares a temporary build machine for App Store signing: puts the certificate in a new keychain and
# downloads the current profiles. Expects these environment variables:
#   DISTRIBUTION_CERTIFICATE           Apple Distribution certificate and key (.p12), as base64
#   DISTRIBUTION_CERTIFICATE_PASSWORD  its password
#   APP_STORE_CONNECT_KEY_ID, APP_STORE_CONNECT_ISSUER_ID, APP_STORE_CONNECT_KEY_FILE

set -euo pipefail

platform="${1:?Usage: install-signing.sh ios|tvos KEYCHAIN}"
keychain="${2:?Usage: install-signing.sh ios|tvos KEYCHAIN}"
case "$platform" in
    ios) profiles=("Cinewisp iOS App Store" "Cinewisp Widget App Store") ;;
    tvos) profiles=("Cinewisp EasyFinTV App Store" "Cinewisp EasyFinTopShelf App Store") ;;
    *) echo "Usage: install-signing.sh ios|tvos KEYCHAIN" >&2; exit 1 ;;
esac

for name in DISTRIBUTION_CERTIFICATE DISTRIBUTION_CERTIFICATE_PASSWORD \
    APP_STORE_CONNECT_KEY_ID APP_STORE_CONNECT_ISSUER_ID APP_STORE_CONNECT_KEY_FILE; do
    if [[ -z "${!name:-}" ]]; then
        echo "$name is missing. docs/releasing.md explains how to set up TestFlight uploads." >&2
        exit 1
    fi
done

umask 077
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-signing.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT

echo "==> Importing the distribution certificate"
keychain_password="$(openssl rand -hex 24)"
base64 --decode <<<"$DISTRIBUTION_CERTIFICATE" >"$work_dir/certificate.p12"
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 7200 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$work_dir/certificate.p12" -k "$keychain" -P "$DISTRIBUTION_CERTIFICATE_PASSWORD" \
    -T /usr/bin/codesign -T /usr/bin/security >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" "$(security default-keychain -d user | tr -d ' "')"
if ! security find-identity -v -p codesigning "$keychain" | grep -Fq "Apple Distribution"; then
    echo "The certificate must be a valid Apple Distribution certificate with its private key." >&2
    exit 1
fi

# altool prints the token among its messages.
token="$(xcrun altool --generate-jwt --api-key "$APP_STORE_CONNECT_KEY_ID" \
    --api-issuer "$APP_STORE_CONNECT_ISSUER_ID" --p8-file-path "$APP_STORE_CONNECT_KEY_FILE" 2>&1 |
    grep -Eo '^eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$' || true)"
if [[ -z "$token" ]]; then
    echo "The App Store Connect key could not be used." >&2
    exit 1
fi
printf 'header = "Authorization: Bearer %s"\n' "$token" >"$work_dir/curl.conf"

destination="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$destination"
for name in "${profiles[@]}"; do
    echo "==> Downloading $name"
    curl --silent --show-error --fail --retry 3 --config "$work_dir/curl.conf" --get \
        --data-urlencode "filter[name]=$name" \
        --data-urlencode "filter[profileState]=ACTIVE" \
        --output "$work_dir/profiles.json" \
        https://api.appstoreconnect.apple.com/v1/profiles
    jq -er --arg name "$name" \
        '[.data[] | select(.attributes.name == $name)] | first | .attributes.profileContent' \
        "$work_dir/profiles.json" >"$work_dir/profile.base64" || {
        echo "No active profile is named $name. Create or renew it in the Apple Developer account." >&2
        exit 1
    }
    base64 --decode <"$work_dir/profile.base64" >"$work_dir/profile"
    security cms -D -i "$work_dir/profile" -o "$work_dir/profile.plist"
    uuid="$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$work_dir/profile.plist")"
    cp "$work_dir/profile" "$destination/$uuid.mobileprovision"
done
echo "Signing is ready."
