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

Install the pinned local development tools:

```sh
brew bundle
```

Install the local pre-push gate once per clone:

```sh
make install-hooks
```

Every push will then run the same validation used by GitHub Actions. Run it manually at any time:

```sh
make validate
```

The validation gate checks patch whitespace, runs SwiftLint, enforces at least 85% line coverage for the testable `EasyFinCore` sources, and builds the iOS and tvOS applications without signing. The platform-specific Keychain adapter is excluded from the coverage calculation because it requires device Keychain integration rather than unit-testable logic. `main` requires the `Validate iOS and Apple TV` GitHub Actions check to pass before merge.

## Project structure

- `EasyFin/` — Shared SwiftUI application screens and AVKit playback
- `Sources/EasyFinCore/` — Jellyfin API models, client, and Keychain storage
- `Tests/EasyFinCoreTests/` — URL, model, and decoding tests
- `EasyFin.xcodeproj/` — iOS and tvOS application targets
- [`docs/client-feature-checklist.md`](docs/client-feature-checklist.md) — Product and implementation roadmap

Dependency automation and security reporting are documented in [.github/dependabot.yml](.github/dependabot.yml) and [.github/SECURITY.md](.github/SECURITY.md).

## Scope

This first release uses Jellyfin's direct-play stream endpoint. It does not yet implement transcoding negotiation, offline downloads, picture-in-picture, playback reporting, subtitles and audio selection, or Live TV.