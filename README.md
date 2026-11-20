# EasyFin

A native SwiftUI Jellyfin client for iPhone, iPad, and Apple TV.

## Features

- Configurable Jellyfin server address
- Username/password sign-in
- Keychain-backed session storage
- Library and media browsing
- Recursive media search
- Item artwork, metadata, and direct playback with AVKit
- Shared implementation with platform-specific iOS and tvOS presentation

## Requirements

- Xcode 16 or newer
- A Jellyfin server
- iOS/iPadOS 17+ or tvOS 17+

## Run

Open [EasyFin.xcodeproj](EasyFin.xcodeproj) in Xcode, select either `EasyFin` or `EasyFinTV`, choose a simulator or device, and run.

The sign-in screen accepts a hostname, IP address with port, or full URL. Scheme-less addresses use HTTP so local Jellyfin servers work without extra configuration. HTTPS is recommended when connecting over the internet.

## Verify

Run the shared core tests:

```sh
swift test
```

Build both application targets without signing:

```sh
xcodebuild -project EasyFin.xcodeproj -scheme EasyFin \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  build CODE_SIGNING_ALLOWED=NO

xcodebuild -project EasyFin.xcodeproj -scheme EasyFinTV \
  -configuration Debug \
  -destination 'generic/platform=tvOS Simulator' \
  build CODE_SIGNING_ALLOWED=NO
```

## Project structure

- `EasyFin/` — Shared SwiftUI application screens and AVKit playback
- `Sources/EasyFinCore/` — Jellyfin API models, client, and Keychain storage
- `Tests/EasyFinCoreTests/` — URL, model, and decoding tests
- `EasyFin.xcodeproj/` — iOS and tvOS application targets

## Scope

This first release uses Jellyfin's direct-play stream endpoint. It does not yet implement transcoding negotiation, offline downloads, picture-in-picture, playback reporting, subtitles and audio selection, or Live TV.