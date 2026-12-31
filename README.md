# Cinewisp

[![Build](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fbenbaran%2Feasyfin%2Fbadges%2Fbuild.json)](https://github.com/benbaran/easyfin/actions/workflows/validation.yml?query=branch%3Amain)
[![Tests](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fbenbaran%2Feasyfin%2Fbadges%2Ftests.json)](https://github.com/benbaran/easyfin/actions/workflows/validation.yml?query=branch%3Amain)
[![Test coverage](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fbenbaran%2Feasyfin%2Fbadges%2Fcoverage.json)](https://github.com/benbaran/easyfin/actions/workflows/validation.yml?query=branch%3Amain)

A native SwiftUI Jellyfin client for iPhone, iPad, and Apple TV. A Mac version is being built and isn't released yet; [its design guide](docs/mac-app-design.md) explains how it works.

The app, Xcode project, targets, schemes, and `CinewispCore` module use Cinewisp names. The GitHub repository address, Apple bundle identifiers, App Group, saved-session keys, and playback links remain unchanged for compatibility.

## Features

- Configurable Jellyfin server address
- Automatic local Jellyfin server discovery when connecting, including a bounded IPv4 port-8096 fallback, and remembered servers
- Server validation and Quick Connect
- Username/password sign-in, also for accounts without a password (Jellyfin 10.9 or later)
- Keychain-backed profiles with fast switching between users and servers
- Cancel adding another profile without signing out of the current one
- Library and media browsing
- Recursive media search
- Item artwork, metadata, negotiated direct/remux/transcode playback with AVKit, and synchronized resume position
- A clean iPhone and iPad player with large play and skip buttons, a timeline with chapter marks and preview pictures, and one-tap subtitles and audio
- Audio/subtitle selection, chapters, Trickplay, AirPlay, Picture-in-Picture, and Siri Remote playback controls
- tvOS Top Shelf recommendations for Continue Watching and Next Up, and a Home Screen widget on iPhone and iPad
- Playlists with simple creation, adding titles from inside the playlist, ordering, and automatic sequential playback
- Clear Home, Browse, My Lists, and Search destinations with visible item actions, and Profile one tap away
- Home starts with what you were watching, then what's next, your libraries, and what's new in each one
- Posters always open a title's page, and wide pictures with a play symbol start playing at once
- A show's page lists the episodes of the season you're watching, with the other seasons below
- Title pages have one clear Play or Resume button, with watched, favorite, and playlist actions below it
- Press and hold any title's picture to start over, mark it watched, favorite it, add it to a playlist, or remove it from Continue Watching
- Open an actor or director to see everything else they're in
- Trailers and extras from your library on the title page, one tap from playing
- Ask Siri to continue watching, find titles in Spotlight, start the highlighted title with the Apple TV remote's Play button, and tap twice to skip on iPhone and iPad
- Downloads on iPhone and iPad: movies, episodes, or whole seasons to watch without a connection, with the watched position sent home afterwards
- Several copies of a movie: the best one plays by itself, and a Version button offers the others in plain words
- Set up a new Apple TV by scanning a code with an iPhone or iPad that's already signed in
- Invite someone to your library from Profile: one link shows them how to get the app and lets them choose their own password. You can delete their account there too
- A sleep timer, an "Are you still watching?" question after several episodes, and shuffle and repeat for music
- Shared implementation with platform-specific iOS and tvOS presentation

## Requirements

- Xcode 27.2 or newer for the validated development and release toolchain
- A Jellyfin server
- iOS/iPadOS 17+ or tvOS 17+, or macOS 15+ for the unreleased Mac version
- Automatic UDP discovery works only when signed with Apple’s multicast networking entitlement; personal-team builds still support bounded HTTP discovery, manual entry, and Quick Connect
- Cleartext HTTP is allowed for local-network servers. HTTPS is required for arbitrary internet hosts.

## Run

Open [Cinewisp.xcodeproj](Cinewisp.xcodeproj) in Xcode, select `Cinewisp`, `CinewispTV`, or `CinewispMac`, choose a simulator or device, and run. The Mac app shares the screens in `Cinewisp` that suit a Mac; its windows, sidebar, menus, and player are in `CinewispMac`.

The connection screen searches for a server each time it opens and remembers servers it finds, even before sign-in. A temporarily unavailable server stays saved for another try but is not automatically selected. You can enter details instead while the search continues. Manual entry accepts a hostname, IP address with port, or full URL. Without `http://` or `https://`, a domain name is tried securely first, and a local name or IP address with HTTP. Apple allows HTTP only for IP addresses, `.local` names, and names without a dot, so a domain name needs HTTPS.

## Verify

For a live, credential-free walkthrough of the latest features, run:

```sh
make demo
```

For the same sample library in the Mac app, run `make demo-mac`.

Demo Mode resets a dedicated simulator. The app then works as it always does, but a pretend server inside debug builds (`Shared/Demo/SampleServer.swift`) answers its requests with sample titles. Playback is simulated; it does not play audio or video. The sample library exists only in Debug builds; release checks confirm that archived apps don't contain it.

Install the pinned local development tools:

```sh
brew bundle
```

Install the lightweight main-branch protection hook once per clone:

```sh
make install-hooks
```

Feature-branch pushes do not run local builds or tests. Required validation runs on the pull request and must pass before merging. To run the full checks locally when needed:

```sh
make validate
```

The validation gate checks patch whitespace, runs SwiftLint, enforces at least 85% line coverage for the testable `CinewispCore` sources, runs the iOS and Apple TV UI tests, checks their bundled privacy manifests, runs the app's own tests on the Mac and the Mac UI tests, and creates unsigned Release archives for iPhone, Apple TV, and Mac. Locally, the UI suites run concurrently on separate simulators. GitHub Actions runs pull request UI tests on the `macos-15` runner with Xcode 16.4 and the iOS and tvOS 18.5 simulators, which is considerably faster than the Xcode 27 runner. Pull requests also run one browse-and-play smoke test with Xcode 27.2 and iOS 27.2. A nightly run, and any manually triggered run, repeats the UI tests with Xcode 27.2 and the 27.2 simulators and adds what pull requests skip: the iPad-only tests, the app's requests against the newest real Jellyfin server with a small made-up library, and pictures of every main screen on iPhone, iPad, Apple TV, and Mac, kept with the run for 30 days as `photographs-…`; problems specific to iOS or tvOS 27 can therefore surface there after merge. Core checks and release archives always use Xcode 27.2. Validation normally runs core, four complementary iPhone test groups, Apple TV checks, the Mac's app and UI tests, and release archives as parallel jobs with separate logs; the required `Validate iOS and Apple TV` check passes only when every job that applies succeeds. New iPhone tests automatically run in group 4, along with the app's unit tests in `CinewispTests`. The same unit tests run first on the Mac, where they answer within minutes and report how much of the app's models they reach; screens are left out of that number, because the UI tests check those. The platform-specific Keychain and UDP adapters are excluded from coverage because they require device integration rather than unit-testable logic.

Each GitHub UI job shows separate build, simulator preparation, test, and privacy-check steps, with phase durations and results in the job summary. `build-for-testing` and `test-without-building` share the same build directory within that job; tests do not rebuild the app. Xcode also reports build timings. Building has a ten-minute limit, preparation five minutes, and testing twenty minutes, within a forty-minute job limit. The iPhone groups get thirty-five minutes for testing and fifty-five for the job, because nightly and manually triggered runs use slower machines. A timeout fails the required check; it does not retry or skip tests. When any UI-job phase fails, CI uploads its Xcode result bundle as a seven-day workflow artifact if one was produced. A timeout or early failure may leave no usable bundle. The tests use demo fixtures; do not put real credentials or private server details in them.

The iPhone groups are listed in `Scripts/run-ui-tests.sh`. Keep the test step of each under twenty minutes in nightly runs, which take about twice as long as pull requests. In [five nightly-style runs](https://github.com/benbaran/easyfin/actions/runs/52942881232), the simulated iPhone started to take up to 2.5 GB of memory 26 to 30 minutes after it had started, and a machine with 7 GB can stand still for minutes then. Shorter groups make this rarer, but don't rule it out: [another run](https://github.com/benbaran/easyfin/actions/runs/52997536345) stood still after 12 and 14 minutes. What starts it isn't known. Building, simulator startup, and Xcode launch and teardown add several minutes to each job, and runner speed varies, so check whole job times when rebalancing. GitHub runs at most five of these macOS jobs at once, so more groups than needed only add waiting.

GitHub's UI jobs build before starting a simulator. With the simulator started first, Xcode sat idle for up to 224 seconds before building on the Xcode 27 runners. Tests still wait for the simulator to finish booting, and a boot failure fails validation.

To check only the unsigned Release archives, run `make validate-release`. This verifies that all three archives use the iOS, tvOS, or macOS 27 SDK or newer; it does not sign or upload them. App Store distribution still requires correctly signed archives and App Store Connect validation.

For pull requests changing only the [allowlisted documentation and website files](Scripts/docs-only-changes.sh), GitHub instead checks patch whitespace and its validation scripts; it does not run the app tests or check page rendering and links. Preview website changes separately. Changes to other files, including new documentation files, workflow files, and scripts, use the full CI gate. Nightly and manually triggered runs also use the full gate. Merging to `main` does not repeat validation: branch protection requires each pull request to pass while up to date with `main`, so the merged code is what was tested. To check `main` at any time, start the workflow manually. The required check fails if classification or the applicable checks fail.

The pre-push hook only blocks pushes from `main`; it does not run validation. Local `make validate` remains available for troubleshooting and explicit verification, but is not required before pushing or opening a pull request. GitHub's required validation, coverage threshold, and branch protection remain unchanged.

For quicker feedback while working, run only what you need:

```sh
make test                                                             # lint, core tests, and script checks
make ui-test TEST=SignInUITests/testManualAddressLoginCompletes   # one iPhone UI test
make ui-test PLATFORM=tvos                                            # all Apple TV UI tests
make ui-test PLATFORM=ipad                                            # iPad-only UI tests (named testIPad...)
./Scripts/test-mac.sh build-for-testing                               # Builds the Mac app and its tests
./Scripts/test-mac.sh test-app                                        # App tests on this Mac; nothing appears on screen
./Scripts/test-mac.sh test-ui                                         # Mac UI tests; they move the pointer and type
CINEWISP_PHOTOGRAPHS=1 make ui-test TEST=PhotographUITests            # pictures of every main screen
./Scripts/test-real-server.sh                                         # the app's requests against a real Jellyfin server
```

Local UI runs keep their build output in `.build/ui-validation` and leave their simulators running, so later runs skip a full rebuild and simulator startup. Delete that folder for a clean build, and run `xcrun simctl shutdown all` to stop every running simulator. Do not run two local UI validations in the same checkout at once.

Apple TV UI tests are included in `make validate` and require an available Apple TV simulator.

## Diagnostics

Failures that the app handles quietly, such as a request that didn't finish, are written to the device's own log and sent nowhere. Entries contain only the kind of request and error, never names, addresses, titles, or sign-in details. To read them, open Console on a Mac, select the device or simulator, and filter by the subsystem `io.github.benbaran.easyfin`. Use `Diagnostics` for new entries so they stay free of private details.

## Project structure

[`docs/where-code-belongs.md`](docs/where-code-belongs.md) explains in one page where to put new code.

- `Shared/` — Screens, playback, and app state for every device, in a folder for each feature
- `iOSAndTV/` — What iPhone, iPad, and Apple TV have in common, but not the Mac
- `iOS/`, `tvOS/`, `Mac/` — What belongs to one device, with its icon and settings
- `TopShelf/` — tvOS Top Shelf extension and deep-link provider
- `Widget/` — Continue Watching widget for iPhone and iPad
- `Core/` — The `CinewispCore` module: Jellyfin API models, client, and Keychain storage, in a local package that every app links
- `Config/` — Build settings, including the version, for every app and extension
- `Tests/` — All tests. `Core/` and `App/` have the same folders inside as the code they check, and `UI/` has one for each device
- `Cinewisp.xcodeproj/` — The apps, their extensions, and their tests. Xcode follows the folders above, so a new file only has to be saved in the right one
- [`docs/client-feature-checklist.md`](docs/client-feature-checklist.md) — Product and implementation roadmap
- [`docs/recommended-features.md`](docs/recommended-features.md) — Prioritized recommended feature summary

When nightly validation of `main` fails, GitHub Actions opens one issue linking to the run, and closes it after a nightly run passes.

Nightly runs, and manual runs on `main`, also update the badges at the top of this page. The build badge covers the release archives, the tests badge covers the core and UI tests, and the coverage badge covers `CinewispCore`. Their values are kept on the `badges` branch, which each run replaces.

Dependency automation and security reporting are documented in [.github/dependabot.yml](.github/dependabot.yml) and [.github/SECURITY.md](.github/SECURITY.md).
Open Dependabot pull requests are automatically configured for squash auto-merge after each merge to `main` and every four hours on weekdays. Stale Dependabot branches are asked to rebase so a fresh required validation run is performed before merge.

## App Store preparation

The iOS app, Apple TV app, widget, and Top Shelf extension include privacy manifests for their required-reason API use. `CA92.1` covers app-only UserDefaults settings, saved servers, filters, and device identification. They also declare `1C8F.1`, because each app shares what to watch next with its extension through an App Group. The iOS app declares `E174.1`, because it checks for free space before a download, and all four `C617.1`, because the shared picture cache removes its oldest files first. `make validate` verifies that the built bundles contain the expected manifests, and that every required-reason API in the source is declared.

These API declarations do not complete App Store privacy disclosures. Before submission, review data sent to the user's media server and complete App Store Connect's privacy questions. Distribution signing, physical-device testing, store assets, and working App Review access are still required. See [Apple's privacy manifest guidance](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files).

### Versions and release notes

The version is set once, as `MARKETING_VERSION` in `Config/Shared.xcconfig`, and shared by both apps and their extensions. Local builds use build number 1. Builds for TestFlight use `Scripts/build-number.sh`, which counts the changes on `main`, so numbers only grow and can be traced to a commit.

After a build is uploaded, `Scripts/publish-release.sh VERSION BUILD` tags its commit (for example, `v1.0-120`) and publishes a GitHub prerelease listing the pull requests since the previous one. Dependency updates are left out of the notes.

### Free trial and purchase

The app is free to download. The first time someone plays something, it offers a 30-day trial, and afterwards a single purchase. Both are in-app purchases on the shared App Store Connect record, so they work on iPhone, iPad, and Apple TV:

| Reference name | Product ID | Type | Price | Family Sharing |
| --- | --- | --- | --- | --- |
| 30-day Trial | `io.github.benbaran.easyfin.trial` | Non-Consumable | Free | Off |
| Full App | `io.github.benbaran.easyfin.full` | Non-Consumable | $1.99 | On |

Apple asks for this setup, including the name of the trial, in [App Review Guideline 3.1.1](https://developer.apple.com/app-store/review/guidelines/#in-app-purchase). The app shows the price from the App Store. While either product is missing, or the App Store can't be reached, the trial isn't offered and everything plays.

Simulators can't use AirPlay. To preview how the player looks while a TV shows the video, start a debug build with `-demo-mode -demo-on-tv`.

Demo Mode shows the last days of a trial without an Apple Account. To preview the other offers, start a debug build with `-ui-testing -ui-testing-signed-in` and `-ui-testing-trial-new` or `-ui-testing-trial-ended`. Add `-ui-testing-purchases-blocked` to see what someone reads when purchases are turned off on their device, or `-ui-testing-purchases-unfinished` for a trial that doesn't start. Real purchases can only be checked with a Sandbox Apple Account or a TestFlight build, where they cost nothing.

### TestFlight uploads

The **TestFlight** workflow, started by hand from the Actions tab, builds `main` for iPhone, iPad, and Apple TV, confirms that the exported apps are signed for the App Store with the right profiles and App Groups, uploads them, and publishes release notes. It needs this one-time setup:

1. In the Apple Developer account, create an App Store Connect profile named `Cinewisp iOS App Store` for `io.github.benbaran.easyfin`, using the Apple Distribution certificate. The two Apple TV profiles named below already exist. The widget's App ID `io.github.benbaran.easyfin.widget` is registered with the App Group `group.io.github.benbaran.easyfin`; create an App Store Connect profile named `Cinewisp Widget App Store` for it. The iPhone and iPad profile must be made, or renewed, after its App ID has the same App Group.
2. In App Store Connect, under **Users and Access → Integrations**, create a team API key with the App Manager role and download it.
3. In Keychain Access, export the Apple Distribution certificate with its private key as a `.p12` file with a password.
4. Add the secrets to the repository's `testflight` environment. Each command without a file asks for the value:

```sh
base64 -i distribution.p12 | gh secret set DISTRIBUTION_CERTIFICATE --env testflight
gh secret set DISTRIBUTION_CERTIFICATE_PASSWORD --env testflight
gh secret set APP_STORE_CONNECT_KEY --env testflight < AuthKey_XXXXXXXXXX.p8
gh secret set APP_STORE_CONNECT_KEY_ID --env testflight
gh secret set APP_STORE_CONNECT_ISSUER_ID --env testflight
```

Then delete the exported `.p12` file. Never put these files in the repository. To build and check a signed package on a Mac that already has the certificate and profiles, without uploading it, run `bash Scripts/archive-for-testflight.sh tvos /path/to/output` (or `ios`, or `macos`, which also needs a Mac Installer Distribution certificate and a profile named `Cinewisp Mac App Store`). The workflow doesn't upload the Mac app, because it isn't on the App Store page yet.

### Signing and icons

The Cinewisp App Store Connect record includes iOS and tvOS under `io.github.benbaran.easyfin`. Both app targets use that identifier for one listing; the embedded Top Shelf extension uses `io.github.benbaran.easyfin.topshelf`, and the widget `io.github.benbaran.easyfin.widget`. Apple requires the extension identifier to add exactly one component to its parent; the former `.tv.topshelf` suffix cannot install under the shared app identifier. The corrected extension is registered and its existing App Group association has been verified. A usable Apple Distribution identity and local App Store exports for both platforms have been verified, including the signed Apple TV app and Top Shelf App Group entitlements and their provisioning profiles. App Store Connect accepts uploads of both apps. Testing on a physical iPad and Apple TV remains.

All five shipping targets use automatic signing with the same configured team. The Mac app is sandboxed, as the Mac App Store requires, and may only connect to a library and hear from one. The iPhone and Apple TV apps, the widget, and the Top Shelf extension share `group.io.github.benbaran.easyfin`, matching the shared snapshot storage. The asset catalog includes an opaque 1024×1024 iPhone/iPad store icon, the existing 400×240 Apple TV home icon with 1x/2x layers, a 1280×768 Apple TV store icon, and 1920×720 and 2320×720 Top Shelf pictures using the same artwork. Apple TV shows a Top Shelf picture when there is nothing to continue watching. App Store Connect rejects the Apple TV app without the wide picture, or if the Top Shelf extension doesn't require `arm64`, so the release check covers both.

`make validate-release` checks these repository settings and image dimensions/opacity before building unsigned iOS, tvOS, and macOS Release archives, then checks the compiled app identifiers and Cinewisp display names. For a quick configuration-only check, run `ruby Scripts/validate-release-configuration.rb "$PWD"`. Neither command verifies distribution certificates, provisioning profiles, registered App Groups, or a signed export.

Automatic Apple TV development signing requires a registered Apple TV. For App Store archiving without one, create manually managed **tvOS App Store Connect** profiles for the main app and Top Shelf, using the same Apple Distribution certificate. The existing registered profile names remain `Cinewisp EasyFinTV App Store` and `Cinewisp EasyFinTopShelf App Store`; renaming the targets does not require replacing these Apple profiles. Xcode-managed profiles cannot be used for manual archive signing.

Keep the repository's automatic signing defaults. Use a temporary configuration outside the repository for this distribution-only archive:

```xcconfig
CODE_SIGN_STYLE = Manual
CODE_SIGN_IDENTITY = Apple Distribution
CINEWISP_PROFILE_CinewispTV = Cinewisp EasyFinTV App Store
CINEWISP_PROFILE_CinewispTopShelf = Cinewisp EasyFinTopShelf App Store
PROVISIONING_PROFILE_SPECIFIER = $(CINEWISP_PROFILE_$(TARGET_NAME))
```

```sh
xcodebuild -project Cinewisp.xcodeproj -scheme CinewispTV -configuration Release \
  -destination 'generic/platform=tvOS' -xcconfig /path/to/tvos-distribution.xcconfig \
  -archivePath /path/to/CinewispTV.xcarchive -allowProvisioningUpdates archive
```

Export this manually signed archive with manual signing and both profiles selected. Do not substitute an unsigned Apple TV archive: a tested export reported success but omitted the App Group from the signed app. Before upload, verify the actual signed entitlements with `codesign -d --entitlements - --xml` and confirm that both the app and Top Shelf, and both embedded profiles, authorize `group.io.github.benbaran.easyfin`.

The iPhone/iPad identifier, Keychain service names, settings keys, App Group, and `easyfin` playback links are unchanged. Apple TV builds installed under the previous separate `.tv` identifier are a different app installation: their private settings and default Keychain access group do not automatically migrate. Those prerelease users must sign in again in the unified build; do not uninstall an old build until its information is no longer needed.

Before submitting:

1. In Xcode, sign in to the Apple Developer account for the configured team and confirm it supports App Store distribution.
2. In Certificates, Identifiers & Profiles, verify the shared main app identifier and embedded Top Shelf identifier. Register the shared App Group and enable it for both Apple TV identifiers.
3. Allow Xcode to create or download the required distribution certificate and provisioning profiles. Local distribution signing and export are now verified; do not put certificates, private keys, or profiles in this repository.
4. Archive both app schemes with signing enabled, then use Organizer's **Distribute App → App Store Connect** workflow to validate and upload each app. Confirm the Apple TV archive includes the signed Top Shelf extension and both components' provisioning profiles authorize the shared App Group.
5. Verify the icons and dynamic Top Shelf display on a physical Apple TV, and test the uploaded builds through TestFlight on iPhone, iPad, and Apple TV. Simulator/unsigned archive success is not evidence that this account and device work is complete.

The Apple TV store artwork is resized from the existing home-icon layers; the home icon and Demo Mode behavior are unchanged. Review its final rendering in App Store Connect before submission.

The static support and privacy website lives in `docs/`. Publish it with GitHub Pages from `main` and `/docs`; `.nojekyll` keeps it dependency-free. The intended support address is `https://benbaran.github.io/easyfin/#support`, and the privacy policy is `https://benbaran.github.io/easyfin/privacy.html`. Verify both pages are publicly reachable before using them in App Store Connect. In the app and Demo Mode, choose Help & Privacy before sign-in or under Profile. On Apple TV, scan a code with another device or choose Details for the addresses.

## Scope

This release negotiates direct play, direct stream, remux, and HLS transcoding with Jellyfin. Music browsing includes artists, albums, songs, and a simple playback queue, verified with Jellyfin 10.11.6 on iOS and tvOS simulators. Sign-in and server requests use the standard Jellyfin `Authorization` header, verified against Jellyfin 10.11.6 and 12.4.0. Videos can be downloaded on iPhone and iPad. Live TV isn't implemented, so those libraries aren't shown.