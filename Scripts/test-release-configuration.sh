#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-release-configuration.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT

prepare_case() {
    fixture="$test_dir/$1"
    mkdir -p "$fixture/iOS/Assets.xcassets" "$fixture/tvOS/Assets.xcassets" "$fixture/CinewispTopShelf" "$fixture/CinewispWidget" \
        "$fixture/Cinewisp.xcodeproj" "$fixture/Config" "$fixture/Sources/CinewispCore/Library"
    cp "$repo_root/Cinewisp.xcodeproj/project.pbxproj" "$fixture/Cinewisp.xcodeproj/"
    plutil -convert xml1 "$fixture/Cinewisp.xcodeproj/project.pbxproj"
    cp "$repo_root/Config/"*.xcconfig "$fixture/Config/"
    cp "$repo_root/iOS/Cinewisp.entitlements" "$repo_root/iOS/Info.plist" "$fixture/iOS/"
    cp "$repo_root/tvOS/CinewispTV.entitlements" "$repo_root/tvOS/Info.plist" "$fixture/tvOS/"
    cp "$repo_root/CinewispTopShelf/CinewispTopShelf.entitlements" "$fixture/CinewispTopShelf/"
    cp "$repo_root/CinewispTopShelf/Info.plist" "$fixture/CinewispTopShelf/"
    cp "$repo_root/CinewispWidget/Info.plist" "$repo_root/CinewispWidget/CinewispWidget.entitlements" "$fixture/CinewispWidget/"
    cp "$repo_root/Sources/CinewispCore/Library/TopShelfStore.swift" "$fixture/Sources/CinewispCore/Library/"
    cp -R "$repo_root/iOS/Assets.xcassets/AppIcon.appiconset" "$fixture/iOS/Assets.xcassets/"
    cp -R "$repo_root/tvOS/Assets.xcassets/TVAppIcon.brandassets" "$fixture/tvOS/Assets.xcassets/"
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
    "$fixture/Cinewisp.xcodeproj/project.pbxproj"
expect_failure "CinewispTopShelf Debug must have a signing team."

prepare_case missing-version
sed -i '' '/^MARKETING_VERSION/d' "$fixture/Config/Shared.xcconfig"
expect_failure "Config/Shared.xcconfig must set one MARKETING_VERSION"

prepare_case settings-in-project
plutil -replace objects.$(ruby -rjson -ropen3 -e '
  objects = JSON.parse(Open3.capture2("plutil", "-convert", "json", "-o", "-", ARGV.fetch(0)).first).fetch("objects")
  project = objects.values.find { |object| object["isa"] == "PBXProject" }
  puts objects.fetch(project.fetch("buildConfigurationList")).fetch("buildConfigurations").first
' "$fixture/Cinewisp.xcodeproj/project.pbxproj").buildSettings.MARKETING_VERSION \
    -string 2.0 "$fixture/Cinewisp.xcodeproj/project.pbxproj"
expect_failure "settings belong in Config, not in the project file."

prepare_case own-version
plutil -replace objects.900000000000000000000004.buildSettings.MARKETING_VERSION \
    -string 2.0 "$fixture/Cinewisp.xcodeproj/project.pbxproj"
expect_failure "CinewispTV Release must use the version and build number shared by the whole project."

prepare_case fixed-build-number
plutil -replace CFBundleVersion -string 7 "$fixture/CinewispTopShelf/Info.plist"
expect_failure "CinewispTopShelf Debug must use the version and build number shared by the whole project."

prepare_case mismatched-team
plutil -replace objects.900000000000000000000004.buildSettings.DEVELOPMENT_TEAM \
    -string DIFFERENT "$fixture/Cinewisp.xcodeproj/project.pbxproj"
expect_failure "All shipping targets must use the same signing team."

prepare_case manual-signing
plutil -replace objects.900000000000000000000004.buildSettings.CODE_SIGN_STYLE \
    -string Manual "$fixture/Cinewisp.xcodeproj/project.pbxproj"
expect_failure "CinewispTV Release must use automatic signing."

prepare_case mismatched-group
/usr/libexec/PlistBuddy -c 'Set :com.apple.security.application-groups:0 group.invalid' \
    "$fixture/CinewispTopShelf/CinewispTopShelf.entitlements"
expect_failure "CinewispTopShelf Debug App Group must match TopShelfStore."

prepare_case widget-without-group
plutil -remove 'com\.apple\.security\.application-groups' "$fixture/CinewispWidget/CinewispWidget.entitlements"
expect_failure "CinewispWidget Debug App Group must match TopShelfStore."

prepare_case missing-store-icon
ruby -rjson -e '
  path = ARGV.fetch(0)
  data = JSON.parse(File.read(path))
  data.fetch("assets").reject! { |asset| asset["size"] == "1280x768" }
  File.write(path, JSON.generate(data))
' "$fixture/tvOS/Assets.xcassets/TVAppIcon.brandassets/Contents.json"
expect_failure "Missing 1280x768 Apple TV icon stack."

prepare_case flat-icon
stack="$fixture/tvOS/Assets.xcassets/TVAppIcon.brandassets/App Icon.imagestack"
cp "$stack/Back.imagestacklayer/Content.imageset/"*.png "$stack/Middle.imagestacklayer/Content.imageset/"
expect_failure "Apple TV icon layers must differ"

prepare_case missing-top-shelf-image
ruby -rjson -e '
  path = ARGV.fetch(0)
  data = JSON.parse(File.read(path))
  data.fetch("assets").reject! { |asset| asset["role"] == "top-shelf-image-wide" }
  File.write(path, JSON.generate(data))
' "$fixture/tvOS/Assets.xcassets/TVAppIcon.brandassets/Contents.json"
expect_failure "Missing 2320x720 Apple TV top-shelf-image-wide."

prepare_case missing-4k-top-shelf-image
ruby -rjson -e '
  path = ARGV.fetch(0)
  data = JSON.parse(File.read(path))
  data.fetch("images").reject! { |image| image["scale"] == "2x" }
  File.write(path, JSON.generate(data))
' "$fixture/tvOS/Assets.xcassets/TVAppIcon.brandassets/Top Shelf Image Wide.imageset/Contents.json"
expect_failure "Missing 2x Apple TV top-shelf-image-wide."

prepare_case wrong-size
cp "$fixture/tvOS/Assets.xcassets/TVAppIcon.brandassets/App Icon.imagestack/Front.imagestacklayer/Content.imageset/Layer.png" \
    "$fixture/tvOS/Assets.xcassets/TVAppIcon.brandassets/App Icon - Large.imagestack/Front.imagestacklayer/Content.imageset/Layer.png"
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
' "$fixture/iOS/Assets.xcassets/AppIcon.appiconset/AppIcon-iOS.png"
expect_failure "Icon image must have no alpha"

prepare_case separate-tv-identifier
plutil -replace objects.900000000000000000000004.buildSettings.PRODUCT_BUNDLE_IDENTIFIER \
    -string io.github.benbaran.easyfin.tv "$fixture/Cinewisp.xcodeproj/project.pbxproj"
expect_failure "CinewispTV Release must use io.github.benbaran.easyfin for the shared App Store listing."

prepare_case nested-extension-identifier
plutil -replace objects.90000000000000000000000A.buildSettings.PRODUCT_BUNDLE_IDENTIFIER \
    -string io.github.benbaran.easyfin.tv.topshelf "$fixture/Cinewisp.xcodeproj/project.pbxproj"
expect_failure "CinewispTopShelf Release must use io.github.benbaran.easyfin.topshelf for the shared App Store listing."

prepare_case old-display-name
/usr/libexec/PlistBuddy -c 'Set :CFBundleDisplayName Previous App' "$fixture/tvOS/Info.plist"
expect_failure "CinewispTV Debug must use Cinewisp as its display name."

prepare_case separate-tv-name
/usr/libexec/PlistBuddy -c 'Set :CFBundleName CinewispTV' "$fixture/tvOS/Info.plist"
expect_failure "CinewispTV Debug must use Cinewisp as its bundle name, the same on every platform."

echo "Release configuration validation tests passed."
