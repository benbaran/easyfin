# EasyFin

A native SwiftUI Jellyfin client for iPhone, iPad, and Apple TV.

## Features

- Configurable Jellyfin server address
- Automatic local Jellyfin server discovery when connecting, including a bounded IPv4 port-8096 fallback, and remembered servers
- Server validation and Quick Connect
- Username/password sign-in
- Keychain-backed profiles with fast switching between users and servers
- Cancel adding another profile without signing out of the current one
- Library and media browsing
- Recursive media search
- Item artwork, metadata, negotiated direct/remux/transcode playback with AVKit, and synchronized resume position
- Audio/subtitle selection, chapters, Trickplay, AirPlay, Picture-in-Picture, and Siri Remote playback controls
- tvOS Top Shelf recommendations for Continue Watching and Next Up
- Playlists with simple creation, ordering, management, and automatic sequential playback
- Clear Home, Browse, My Lists, Search, and Profile destinations with visible item actions
- Recently Added opens shows to their seasons and episodes while playable titles start directly
- Item details keep Play or Resume prominent, with watched, favorite, and playlist actions under More
- Shared implementation with platform-specific iOS and tvOS presentation

## Requirements

- Xcode 27.2 or newer for the validated development and release toolchain
- A Jellyfin server
- iOS/iPadOS 17+ or tvOS 17+
- Automatic UDP discovery works only when signed with Apple’s multicast networking entitlement; personal-team builds still support bounded HTTP discovery, manual entry, and Quick Connect
- Cleartext HTTP is allowed for local-network servers. HTTPS is required for arbitrary internet hosts.

## Run

Open [EasyFin.xcodeproj](EasyFin.xcodeproj) in Xcode, select either `EasyFin` or `EasyFinTV`, choose a simulator or device, and run.

The connection screen searches for a server each time it opens and remembers servers it finds, even before sign-in. A temporarily unavailable server stays saved for another try but is not automatically selected. You can enter details instead while the search continues. Manual entry accepts a hostname, IP address with port, or full URL. Scheme-less addresses use HTTP so local Jellyfin servers work without extra configuration. HTTPS is recommended when connecting over the internet.

## Verify

For a live, credential-free walkthrough of the latest features, run:

```sh
make demo
```

Demo Mode resets a dedicated simulator and uses local fixture data for server confirmation, sign-in, home rails, music browsing, and playback controls. Playback is simulated; it does not play audio or video. It is available only through a development launch argument and is not shown in production UI.

Install the pinned local development tools:

```sh
brew bundle
```

Install the local pre-push gate once per clone:

```sh
make install-hooks
```

Every push must then have successful full local validation for the files and environment being pushed. Run the checks manually at any time:

```sh
make validate
```

The validation gate checks patch whitespace, runs SwiftLint, enforces at least 85% line coverage for the testable `EasyFinCore` sources, runs the iOS and Apple TV UI tests, checks their bundled privacy manifests, and creates unsigned Release archives for both platforms. Locally, the UI suites run concurrently on separate simulators. GitHub Actions uses Xcode 27.2 and the iOS 27.2 simulator runtime, and normally runs core, two complementary iOS test groups, Apple TV checks, and release archives as parallel jobs with separate logs; the required `Validate iOS and Apple TV` check passes only when all five succeed. Newly added iOS tests automatically run in the remaining-tests group. The platform-specific Keychain and UDP adapters are excluded from coverage because they require device integration rather than unit-testable logic.

Each GitHub UI test step times out after 25 minutes, leaving time within the 30-minute job limit for cleanup. A timeout fails the required check; it does not retry or skip tests. When a UI test step fails, CI uploads its Xcode result bundle as a seven-day workflow artifact if one was produced. A timeout or early failure may leave no usable bundle. The tests use demo fixtures; do not put real credentials or private server details in them.

GitHub's iPhone jobs explicitly wait for the selected simulator to finish booting before building and running UI tests. This is a candidate mitigation for slow simulator startup, not a confirmed fix for intermittent launch failures; a boot failure still fails validation.

To check only the unsigned Release archives, run `make validate-release`. This verifies that both archives use the iOS or tvOS 27 SDK or newer; it does not sign or upload them. App Store distribution still requires correctly signed archives and App Store Connect validation.

For pull requests changing only the [allowlisted documentation and website files](Scripts/docs-only-changes.sh), GitHub instead checks patch whitespace and its validation scripts; it does not run the app tests or check page rendering and links. Preview website changes separately. Changes to other files, including new documentation files, workflow files, and scripts, use the full CI gate. Pushes to `main` and manually triggered runs also use the full gate. The required check fails if classification or the applicable checks fail.

`make validate` always runs the full local gate and records a successful snapshot inside Git's local metadata. Both it and the pre-push hook use Xcode's command environment. The hook reuses that success only when all tracked and non-ignored untracked files, executable bits, environment variables (except invocation bookkeeping), tool versions, and simulator configurations still match. Committing the tested files does not invalidate their unchanged contents. Ignored build artifacts and simulator boot state do not affect the snapshot. Changed inputs, a failed validation, or a missing or invalid receipt trigger the full gate again; changes during validation prevent recording reusable success. Missing tools or unreadable inputs fail explicitly. The hook rejects pushes of a different commit or with uncommitted tracked changes so it tests the commit being pushed. GitHub's required checks still run independently.

To run the Apple TV remote navigation tests, choose an available tvOS simulator from `xcrun simctl list devices available` and substitute its identifier:

```sh
xcodebuild -project EasyFin.xcodeproj -scheme EasyFinTV -destination 'id=SIMULATOR_UDID' \
  test -only-testing:EasyFinTVUITests CODE_SIGNING_ALLOWED=NO
```

These fixture-based tests are included in `make validate` and require an available Apple TV simulator.

## Project structure

- `EasyFin/` — Shared SwiftUI application screens and AVKit playback
- `EasyFinTopShelf/` — tvOS Top Shelf extension and deep-link provider
- `Sources/EasyFinCore/` — Jellyfin API models, client, and Keychain storage
- `Tests/EasyFinCoreTests/` — URL, model, and decoding tests
- `EasyFin.xcodeproj/` — iOS and tvOS application targets
- [`docs/client-feature-checklist.md`](docs/client-feature-checklist.md) — Product and implementation roadmap
- [`docs/recommended-features.md`](docs/recommended-features.md) — Prioritized recommended feature summary

Dependency automation and security reporting are documented in [.github/dependabot.yml](.github/dependabot.yml) and [.github/SECURITY.md](.github/SECURITY.md).
Open Dependabot pull requests are automatically configured for squash auto-merge. Stale Dependabot branches are asked to rebase so a fresh required validation run is performed before merge.

## App Store preparation

The iOS app, Apple TV app, and Top Shelf extension include privacy manifests for their required-reason API use. `CA92.1` covers app-only UserDefaults settings, saved servers, filters, and device identification. The Apple TV app and extension also declare `1C8F.1` for their shared App Group Top Shelf snapshot. `make validate` verifies that the built bundles contain the expected manifests.

These API declarations do not complete App Store privacy disclosures. Before submission, review data sent to the user's media server and complete App Store Connect's privacy questions. Distribution signing, physical-device testing, store assets, and working App Review access are still required. See [Apple's privacy manifest guidance](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files).

The static support and privacy website lives in `docs/`. Publish it with GitHub Pages from `main` and `/docs`; `.nojekyll` keeps it dependency-free. The intended support address is `https://benbaran.github.io/easyfin/#support`, and the privacy policy is `https://benbaran.github.io/easyfin/privacy.html`. Verify both pages are publicly reachable before using them in App Store Connect. In the app and Demo Mode, choose Help & Privacy before sign-in or under Profile. On Apple TV, scan a code with another device or choose Details for the addresses.

## Scope

This release negotiates direct play, direct stream, remux, and HLS transcoding with Jellyfin. Music browsing includes artists, albums, songs, and a simple playback queue, verified with Jellyfin 10.11.6 on iOS and tvOS simulators. Sign-in and server requests use the standard Jellyfin `Authorization` header, verified against Jellyfin 10.11.6 and 12.4.0. Offline downloads and Live TV are not yet implemented.