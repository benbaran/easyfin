#!/usr/bin/env bash

# Usage: check-signed-app.sh APP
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
    local bundle="$1" identifier="$2" needs_app_group="$3"
    local name signed="$work_dir/signed.plist" profile="$work_dir/profile.plist"
    name="$(basename "$bundle")"
    [[ -d "$bundle" ]] || fail "$name is missing."
    codesign --verify --strict "$bundle" || fail "$name has an invalid signature."
    codesign -d --entitlements - --xml "$bundle" >"$signed" 2>/dev/null
    [[ -f "$bundle/embedded.mobileprovision" ]] || fail "$name has no embedded profile."
    security cms -D -i "$bundle/embedded.mobileprovision" -o "$profile"

    [[ "$(read_value "$bundle/Info.plist" :CFBundleIdentifier)" == "$identifier" ]] ||
        fail "$name must use $identifier."
    [[ "$(read_value "$signed" :application-identifier)" == *."$identifier" ]] ||
        fail "$name is not signed as $identifier."
    [[ "$(read_value "$signed" :get-task-allow)" != true ]] ||
        fail "$name is signed for development, not the App Store."
    [[ -z "$(read_value "$profile" :ProvisionedDevices)" ]] ||
        fail "$name has a profile limited to certain devices."
    if [[ "$needs_app_group" == yes ]]; then
        read_value "$signed" :com.apple.security.application-groups | grep -Eq "^ *$app_group\$" ||
            fail "$name is not signed for $app_group."
        read_value "$profile" :Entitlements:com.apple.security.application-groups | grep -Eq "^ *$app_group\$" ||
            fail "The profile in $name does not allow $app_group."
    fi
    echo "Verified the signature and profile of $name."
}

case "$(basename "$app")" in
    Cinewisp.app)
        check_bundle "$app" io.github.benbaran.easyfin no
        ;;
    CinewispTV.app)
        check_bundle "$app" io.github.benbaran.easyfin yes
        check_bundle "$app/PlugIns/CinewispTopShelf.appex" io.github.benbaran.easyfin.topshelf yes
        ;;
    *)
        fail "Expected Cinewisp.app or CinewispTV.app."
        ;;
esac
