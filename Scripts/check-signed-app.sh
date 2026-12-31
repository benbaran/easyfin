#!/usr/bin/env bash

# Usage: check-signed-app.sh APP
# Works for the apps of iPhone and iPad, Apple TV, and Mac.
# Confirms that an exported app, and any extension inside it, is signed for the App Store and that both the
# signature and the embedded profile allow what the app needs. Export can succeed without these.

set -euo pipefail

app="${1:?Usage: check-signed-app.sh APP}"
app_group="group.io.github.benbaran.easyfin"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-signed-app.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT

fail() {
    echo "$1" >&2
    exit 1
}

read_value() {
    /usr/libexec/PlistBuddy -c "Print $2" "$1" 2>/dev/null || true
}

check_bundle() {
    local bundle="$1" identifier="$2" contents="$1" prefix="" extension=mobileprovision
    local name signed="$work_dir/signed.plist" profile="$work_dir/profile.plist"
    if [[ -d "$bundle/Contents" ]]; then
        # A Mac app keeps the same things elsewhere, under longer names.
        contents="$bundle/Contents"
        prefix=com.apple.
        extension=provisionprofile
    fi
    name="$(basename "$bundle")"
    [[ -d "$bundle" ]] || fail "$name is missing."
    codesign --verify --strict "$bundle" || fail "$name has an invalid signature."
    codesign -d --entitlements - --xml "$bundle" >"$signed" 2>/dev/null
    [[ -f "$contents/embedded.$extension" ]] || fail "$name has no embedded profile."
    security cms -D -i "$contents/embedded.$extension" -o "$profile"

    [[ "$(read_value "$contents/Info.plist" :CFBundleIdentifier)" == "$identifier" ]] ||
        fail "$name must use $identifier."
    [[ "$(read_value "$signed" ":${prefix}application-identifier")" == *."$identifier" ]] ||
        fail "$name is not signed as $identifier."
    [[ "$(read_value "$signed" ":${prefix}${prefix:+security.}get-task-allow")" != true ]] ||
        fail "$name is signed for development, not the App Store."
    [[ -z "$(read_value "$profile" :ProvisionedDevices)" ]] ||
        fail "$name has a profile limited to certain devices."
    if [[ -n "$prefix" ]]; then
        # The Mac App Store only takes sandboxed apps, and this one has to reach a library.
        for permission in app-sandbox network.client network.server; do
            [[ "$(read_value "$signed" ":com.apple.security.$permission")" == true ]] ||
                fail "$name is not signed for com.apple.security.$permission."
        done
        echo "Verified the signature and profile of $name."
        return
    fi
    read_value "$signed" :com.apple.security.application-groups | grep -Eq "^ *$app_group\$" ||
        fail "$name is not signed for $app_group."
    read_value "$profile" :Entitlements:com.apple.security.application-groups | grep -Eq "^ *$app_group\$" ||
        fail "The profile in $name does not allow $app_group."
    echo "Verified the signature and profile of $name."
}

case "$(basename "$app")" in
    Cinewisp.app)
        check_bundle "$app" io.github.benbaran.easyfin
        [[ -d "$app/Contents" ]] ||
            check_bundle "$app/PlugIns/CinewispWidget.appex" io.github.benbaran.easyfin.widget
        ;;
    CinewispTV.app)
        check_bundle "$app" io.github.benbaran.easyfin
        check_bundle "$app/PlugIns/CinewispTopShelf.appex" io.github.benbaran.easyfin.topshelf
        ;;
    *)
        fail "Expected Cinewisp.app or CinewispTV.app."
        ;;
esac
