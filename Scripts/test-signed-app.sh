#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-signed-app-test.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
mkdir "$test_dir/bin"
group=group.io.github.benbaran.easyfin

# The stand-ins read what each bundle is "signed" with from files beside its Info.plist.
cat >"$test_dir/bin/codesign" <<'EOF'
#!/usr/bin/env bash
bundle="${!#}"
case "$1" in
    --verify) [[ ! -e "$bundle/broken-signature" ]] ;;
    -d) cat "$bundle/signed.plist" ;;
esac
EOF
cat >"$test_dir/bin/security" <<'EOF'
#!/usr/bin/env bash
[[ "$1 $2 $3 $5" == "cms -D -i -o" ]] && cp "$4" "$6"
EOF
chmod +x "$test_dir/bin/"*

plist() {
    plutil -create xml1 "$1"
}
make_mac_app() {
    mac="$test_dir/apps/mac/Cinewisp.app"
    rm -rf "$mac"
    mkdir -p "$mac/Contents"
    plist "$mac/Contents/Info.plist"
    plutil -insert CFBundleIdentifier -string io.github.benbaran.easyfin "$mac/Contents/Info.plist"
    plist "$mac/signed.plist"
    plutil -insert 'com\.apple\.application-identifier' -string TEAM.io.github.benbaran.easyfin "$mac/signed.plist"
    for permission in 'app-sandbox' 'network\.client' 'network\.server'; do
        plutil -insert "com\.apple\.security\.$permission" -bool true "$mac/signed.plist"
    done
    plist "$mac/Contents/embedded.provisionprofile"
}
make_bundle() {
    local bundle="$1" identifier="$2"
    mkdir -p "$bundle"
    plist "$bundle/Info.plist"
    plutil -insert CFBundleIdentifier -string "$identifier" "$bundle/Info.plist"
    plist "$bundle/signed.plist"
    plutil -insert application-identifier -string "TEAM.$identifier" "$bundle/signed.plist"
    plutil -insert 'com\.apple\.security\.application-groups' -json "[\"$group\"]" "$bundle/signed.plist"
    plist "$bundle/embedded.mobileprovision"
    plutil -insert Entitlements -json "{\"com.apple.security.application-groups\":[\"$group\"]}" \
        "$bundle/embedded.mobileprovision"
}
prepare() {
    rm -rf "$test_dir/apps"
    tv="$test_dir/apps/CinewispTV.app"
    shelf="$tv/PlugIns/CinewispTopShelf.appex"
    make_bundle "$tv" io.github.benbaran.easyfin
    make_bundle "$shelf" io.github.benbaran.easyfin.topshelf
}
check() {
    PATH="$test_dir/bin:$PATH" bash "$repo_root/Scripts/check-signed-app.sh" "$1" >"$test_dir/output" 2>&1
}
expect_failure() {
    if check "${2:-$tv}"; then
        echo "Expected the signed app check to fail: $1" >&2
        exit 1
    fi
    if ! grep -Fq "$1" "$test_dir/output"; then
        cat "$test_dir/output" >&2
        echo "Expected diagnostic: $1" >&2
        exit 1
    fi
}

prepare
check "$tv" || { cat "$test_dir/output" >&2; exit 1; }
make_bundle "$test_dir/apps/Cinewisp.app" io.github.benbaran.easyfin
make_bundle "$test_dir/apps/Cinewisp.app/PlugIns/CinewispWidget.appex" io.github.benbaran.easyfin.widget
check "$test_dir/apps/Cinewisp.app" || { cat "$test_dir/output" >&2; exit 1; }
rm -rf "$test_dir/apps/Cinewisp.app/PlugIns"
if check "$test_dir/apps/Cinewisp.app" || ! grep -Fq "CinewispWidget.appex is missing." "$test_dir/output"; then
    echo "A missing widget must be reported." >&2
    exit 1
fi

prepare
touch "$shelf/broken-signature"
expect_failure "CinewispTopShelf.appex has an invalid signature."

prepare
rm -rf "$shelf"
expect_failure "CinewispTopShelf.appex is missing."

prepare
rm "$tv/embedded.mobileprovision"
expect_failure "CinewispTV.app has no embedded profile."

prepare
plutil -remove 'com\.apple\.security\.application-groups' "$tv/signed.plist"
expect_failure "CinewispTV.app is not signed for $group."

prepare
plutil -remove Entitlements "$shelf/embedded.mobileprovision"
expect_failure "The profile in CinewispTopShelf.appex does not allow $group."

prepare
plutil -insert get-task-allow -bool true "$tv/signed.plist"
expect_failure "CinewispTV.app is signed for development, not the App Store."

prepare
plutil -insert ProvisionedDevices -json '["device"]' "$tv/embedded.mobileprovision"
expect_failure "CinewispTV.app has a profile limited to certain devices."

prepare
plutil -replace application-identifier -string TEAM.io.example.other "$shelf/signed.plist"
expect_failure "CinewispTopShelf.appex is not signed as io.github.benbaran.easyfin.topshelf."

make_mac_app
check "$mac" || { cat "$test_dir/output" >&2; exit 1; }

rm "$mac/Contents/embedded.provisionprofile"
expect_failure "Cinewisp.app has no embedded profile." "$mac"

make_mac_app
plutil -remove 'com\.apple\.security\.app-sandbox' "$mac/signed.plist"
expect_failure "Cinewisp.app is not signed for com.apple.security.app-sandbox." "$mac"

make_mac_app
plutil -insert 'com\.apple\.security\.get-task-allow' -bool true "$mac/signed.plist"
expect_failure "Cinewisp.app is signed for development, not the App Store." "$mac"

if bash "$repo_root/Scripts/install-signing.sh" ios "$test_dir/unused.keychain" >"$test_dir/output" 2>&1 ||
    ! grep -Fq "DISTRIBUTION_CERTIFICATE is missing" "$test_dir/output"; then
    echo "Missing signing details must be reported before anything changes." >&2
    exit 1
fi
echo "Signed app validation tests passed."
