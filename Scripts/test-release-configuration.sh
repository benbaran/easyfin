#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/easyfin-release-configuration.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT

prepare_case() {
    fixture="$test_dir/$1"
    mkdir -p "$fixture/EasyFin/Assets.xcassets" "$fixture/EasyFinTopShelf" \
        "$fixture/EasyFin.xcodeproj" "$fixture/Sources/EasyFinCore"
    cp "$repo_root/EasyFin.xcodeproj/project.pbxproj" "$fixture/EasyFin.xcodeproj/"
    plutil -convert xml1 "$fixture/EasyFin.xcodeproj/project.pbxproj"
    cp "$repo_root/EasyFin/EasyFinTV.entitlements" "$fixture/EasyFin/"
    cp "$repo_root/EasyFinTopShelf/EasyFinTopShelf.entitlements" "$fixture/EasyFinTopShelf/"
    cp "$repo_root/EasyFin/Info-iOS.plist" "$repo_root/EasyFin/Info-tvOS.plist" "$fixture/EasyFin/"
    cp "$repo_root/EasyFinTopShelf/Info.plist" "$fixture/EasyFinTopShelf/"
    cp "$repo_root/Sources/EasyFinCore/TopShelfStore.swift" "$fixture/Sources/EasyFinCore/"
    cp -R "$repo_root/EasyFin/Assets.xcassets/AppIcon.appiconset" \
        "$repo_root/EasyFin/Assets.xcassets/TVAppIcon.brandassets" "$fixture/EasyFin/Assets.xcassets/"
}

expect_failure() {
    local message="$1"
    if ruby "$repo_root/Scripts/validate-release-configuration.rb" "$fixture" \
        >"$fixture/output" 2>&1; then
        echo "Expected release configuration validation to fail: $fixture" >&2
        exit 1
    fi
    if ! grep -Fq "$message" "$fixture/output"; then
        cat "$fixture/output" >&2
        echo "Expected diagnostic: $message" >&2
        exit 1
    fi
}

prepare_case valid
ruby "$repo_root/Scripts/validate-release-configuration.rb" "$fixture"

prepare_case missing-team
plutil -remove objects.900000000000000000000009.buildSettings.DEVELOPMENT_TEAM \
    "$fixture/EasyFin.xcodeproj/project.pbxproj"
expect_failure "EasyFinTopShelf Debug must have a signing team."

prepare_case mismatched-team
plutil -replace objects.900000000000000000000004.buildSettings.DEVELOPMENT_TEAM \
    -string DIFFERENT "$fixture/EasyFin.xcodeproj/project.pbxproj"
expect_failure "All shipping targets must use the same signing team."

prepare_case manual-signing
plutil -replace objects.900000000000000000000004.buildSettings.CODE_SIGN_STYLE \
    -string Manual "$fixture/EasyFin.xcodeproj/project.pbxproj"
expect_failure "EasyFinTV Release must use automatic signing."

prepare_case mismatched-group
/usr/libexec/PlistBuddy -c 'Set :com.apple.security.application-groups:0 group.invalid' \
    "$fixture/EasyFinTopShelf/EasyFinTopShelf.entitlements"
expect_failure "EasyFinTopShelf Debug App Group must match TopShelfStore."

prepare_case missing-store-icon
ruby -rjson -e '
  path = ARGV.fetch(0)
  data = JSON.parse(File.read(path))
  data.fetch("assets").reject! { |asset| asset["size"] == "1280x768" }
  File.write(path, JSON.generate(data))
' "$fixture/EasyFin/Assets.xcassets/TVAppIcon.brandassets/Contents.json"
expect_failure "Missing 1280x768 Apple TV icon stack."

prepare_case wrong-size
cp "$fixture/EasyFin/Assets.xcassets/TVAppIcon.brandassets/App Icon.imagestack/Front.imagestacklayer/Content.imageset/Layer.png" \
    "$fixture/EasyFin/Assets.xcassets/TVAppIcon.brandassets/App Icon - Large.imagestack/Front.imagestacklayer/Content.imageset/Layer.png"
expect_failure "Icon image must be 1280x768"

prepare_case transparent-ios-icon
ruby -rzlib -e '
  chunk = ->(type, data) {
    [data.bytesize].pack("N") + type + data + [Zlib.crc32(type + data)].pack("N")
  }
  header = [1024, 1024, 8, 6, 0, 0, 0].pack("N2C5")
  pixels = ("\0" + "\0\0\0\0" * 1024) * 1024
  png = "\x89PNG\r\n\x1a\n".b + chunk.call("IHDR", header) +
    chunk.call("IDAT", Zlib.deflate(pixels)) + chunk.call("IEND", "")
  File.binwrite(ARGV.fetch(0), png)
' "$fixture/EasyFin/Assets.xcassets/AppIcon.appiconset/AppIcon-iOS.png"
expect_failure "Icon image must have no alpha"

prepare_case separate-tv-identifier
plutil -replace objects.900000000000000000000004.buildSettings.PRODUCT_BUNDLE_IDENTIFIER \
    -string io.github.benbaran.easyfin.tv "$fixture/EasyFin.xcodeproj/project.pbxproj"
expect_failure "EasyFinTV Release must use io.github.benbaran.easyfin for the shared App Store listing."

prepare_case nested-extension-identifier
plutil -replace objects.90000000000000000000000A.buildSettings.PRODUCT_BUNDLE_IDENTIFIER \
    -string io.github.benbaran.easyfin.tv.topshelf "$fixture/EasyFin.xcodeproj/project.pbxproj"
expect_failure "EasyFinTopShelf Release must use io.github.benbaran.easyfin.topshelf for the shared App Store listing."

prepare_case old-display-name
/usr/libexec/PlistBuddy -c 'Set :CFBundleDisplayName EasyFin' "$fixture/EasyFin/Info-tvOS.plist"
expect_failure "EasyFinTV Debug must use Cinewisp as its display name."

echo "Release configuration validation tests passed."
