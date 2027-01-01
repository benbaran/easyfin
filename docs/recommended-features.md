# Recommended Features

This document is the short, prioritized product roadmap for Cinewisp. For detailed implementation tasks and exit criteria, see [client-feature-checklist.md](client-feature-checklist.md).

## Completed

- [x] Manual server address entry and Jellyfin default-port fallback
- [x] Local UDP discovery with bounded HTTP fallback, including servers in containers that name an unreachable address
- [x] Search automatically whenever the connection screen opens, with manual entry available during discovery
- [x] Saved servers
- [x] Remember validated discovered servers before sign-in and retain temporarily unavailable servers for later retry
- [x] Username/password login and Quick Connect
- [x] Keychain session storage
- [x] A connection flow that anyone can follow
- [x] Apple TV-specific cinematic onboarding
- [x] Library and search browsing
- [x] Jellyfin PlaybackInfo and AVPlayer device-profile negotiation
- [x] Prefer direct play and direct stream/remux before transcoding when supported
- [x] Resume position and playback start/progress/stop reporting
- [x] One library at home and away: add a second address once, and the app switches by itself
- [x] Stay signed in when the server is only starting up or briefly unreachable
- [x] No endless waiting: slow screens say so, and videos that never arrive offer Try Again
- [x] Say why a video waits (converting, loading, reconnecting, no answer, or offline), with Lower Quality when that helps
- [x] Resume a converted video at its place right away, without converting the beginning first
- [x] Recover by itself when a video breaks off, can't be read, or has no picture, and otherwise say what's wrong and what to try

## Next: Playback controls

- [x] Audio-track selection
- [x] Subtitle-track selection
- [x] Saved subtitle sizes
- [x] Fast starts and accurate skips, keeping the original picture and surround sound with subtitles on
- [x] Playback speed
- [x] Chapters and Trickplay thumbnail scrubbing
- [x] Skip intro and skip credits
- [x] AirPlay and Picture-in-Picture, with this device as the remote and free for browsing while a TV plays
- [x] A simple iPhone and iPad player: large play and 10-second skip buttons, a timeline with chapter marks and preview pictures, one-tap subtitles, audio, and chapters, a fill-screen button, and controls that step aside while a video plays
- [x] Show the server's preview pictures while choosing a moment; they were read in the wrong order and never appeared
- [x] Apple TV playback in the system's own player, with subtitles, audio, speed, video quality, chapters, Skip, and Next Episode in its playback bar, hidden while a video plays
- [x] Control Center and Now Playing controls

## Home and discovery

- [x] Continue Watching
- [x] Next Up
- [x] Recently Added, recommended titles, and collection rails
- [x] Libraries on Home, and a Recently Added row for each library whose heading opens everything new in it
- [x] Wide cards that prefer pictures including the title, and new episodes shown under their show's poster and name
- [x] Open a title's page from every poster, and play at once only from wide pictures with a play symbol
- [x] The episodes of the current season on the show's own page
- [x] Watched/unwatched and favorite controls
- [x] First-class season and episode navigation
- [x] Genre/studio browsing, collections, cast, and similar-title details
- [x] Sort and watched/favorite/genre/studio/year filters
- [x] Multi-user and multi-server switching
- [x] A page for every profile, to see it, change its picture, password, or address, and remove it
- [x] Cancel profile setup without changing the current profile

## Apple TV polish

- [x] Sign in by scanning a code with an iPhone or iPad that's already signed in
- [x] Invite someone with one link that explains how to get the app and signs them in
- [ ] Each Apple TV user opens their own profile
- [x] tvOS Top Shelf Continue Watching and Next Up, or recently added videos when there is nothing to continue
- [x] Siri Remote playback, seeking, timeline, and focus feedback
- [x] The remote's Play button starts the highlighted title
- [x] Frame-rate matching, next-episode prompts, and reconnect status
- [x] Large profile and server tiles
- [ ] Poster-wall home screen

## Clear interface and navigation

- [x] Home, Browse, My Lists, and Search destinations, with Profile one tap away from each (a tab on Apple TV, a button on iPhone and iPad)
- [x] iPad sidebar and Apple TV Browse/Back navigation with fixtures
- [ ] Visible item actions and inline list creation
- [x] Unified loading, empty, and retry states
- [x] Recognizable device names for Quick Connect approval and the server's device list
- [x] Plain explanation for servers that have not finished first-time setup
- [x] Verify Apple TV focus across primary tabs, My Lists, music navigation, and the playback timeline; confirm Back restoration from Browse and playback
- [x] VoiceOver card summaries
- [x] Accessible playlist action labels and touch targets, with a large-text layout tested on iPhone and iPad
- [x] Readable item-detail metadata at accessibility text sizes, with primary action touch targets tested on iPhone and iPad
- [x] Simplify title pages: edge-to-edge picture, the title's logo, one Play button, and small labeled actions
- [x] Large Resume picture on Home, and a full-screen scene behind Apple TV's Home and title pages
- [x] Genres in Browse, round cast portraits, and Who's Watching for shared devices
- [x] Several columns wherever a screen has room, and no large titles that repeat the tab bar
- [x] Add titles from inside a playlist
- [x] Popups with one consistent layout on every device, and seasons, albums, and artists shown as pictures
- [x] Label the playback timeline seek control
- [x] Verify Dynamic Type and 44-point touch targets for primary navigation and item actions
- [ ] Complete a VoiceOver and Apple TV focus-visibility review across core workflows
- [x] Verify iPad profile switching with test fixtures
- [x] Apply a neutral black-and-white accent, accessible iOS Help toolbar dismissal, matching item-action widths, and native playlist editor actions with saving feedback; verify large-text Help, item actions, and create/rename/cancel journeys on iPhone and iPad
- [x] Use one non-overlapping player control row with accessible icon labels and 44-point targets; verify compact iPhone and iPad video controls in portrait/landscape and compact iPhone music controls at normal and largest text sizes
- [x] One minimal, compact style shared by every iPhone, iPad, and Apple TV screen (`Shared/Design/`), with readable secondary text and plain setup wording
- [x] Review every screen against Apple's design and accessibility guidance: full-size tap areas, readable accent contrast, names on player buttons, whole titles on cards, and layouts that hold together at the largest text size
- [x] Check page consistency automatically: lint rules reject spacing, fonts, colors, and button styles outside the shared style, and UI tests audit tap areas and spoken names on the main screens
- [x] Second walk through every screen: soft fades in popups, hints below their fields, one symbol style in lists, album covers and song numbers on Apple TV, and signing in from the keyboard
- [ ] Review remaining compact-layout inconsistencies: long genre/studio and music-queue rows, and sheet behavior with unsaved edits
- [x] Scroll Home to the Recently Added movie in its UI journey instead of assuming it's already visible

Follow Apple's [buttons](https://developer.apple.com/design/human-interface-guidelines/buttons),
[toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), and
[sheets](https://developer.apple.com/design/human-interface-guidelines/sheets) guidance:
use standard controls and symbols, one prominent primary action, consistent action sizes,
44-point touch targets, and predictable dismissal separate from saving.

## Differentiating features

- [x] Playlists with create, rename, delete, ordering, and queue playback
- [x] Fixture-tested artist, album, and song browsing with a simple music player and queue
- [x] Verify Jellyfin 10.11.6 music playback, transcoding, and automatic queue advancement on iOS and tvOS simulators
- [x] Restore sign-in compatibility with Jellyfin 12.4.0
- [ ] Music lyrics and Instant Mix
- [ ] Live TV, guide, DVR, and recordings
- [ ] SyncPlay
- [x] Play the best copy of a title that has several, and let people pick a smaller one or another cut
- [x] Find missing subtitles, and show late or early ones on time, without leaving the video
- [x] Change subtitles and languages while the video goes on, and keep a paused video ready
- [x] Ask Siri to continue watching or play a title, and open titles from Spotlight
- [x] Tap twice beside the picture to skip on iPhone and iPad
- [x] Trailers and extras from the library on the title page
- [x] Home Screen widget with Continue Watching (iPhone and iPad)
- [x] Try everything free for 30 days, then buy the app once

## Offline and resilience

- [x] Downloads with storage controls (iPhone and iPad)
- [x] Background transfer progress and retry
- [x] Offline playback and resume synchronization
- [x] Wait for Wi-Fi before downloading, unless someone chooses otherwise
- [ ] Browse the library itself without a connection
- [ ] Choose among several spoken languages in a download

## Recommended next milestone

Complete App Store readiness while keeping the compact-layout improvements queued.

A native [Mac version](client-feature-checklist.md#mac-version-after-102) of the same app runs, and is next to be tried with a real
library. It also brings AirPlay from a Mac to TVs that refuse the iPad version.

## Project review follow-ups

Prioritized from the December 2026 review. See the
[detailed follow-ups](client-feature-checklist.md#project-review-follow-ups-december-2026) for the full list and
the items that need confirmation first.

- [x] Fix the Next Episode prompt
- [x] Keep the viewer's place after Try Again
- [x] Fix audio and subtitle switching, verified with real media
- [x] Guard direct streams against formats Apple devices can't play
- [x] Show a placeholder for missing artwork
- [x] Give the subtitle size menu its own name
- [x] Label recap and preview skip buttons accurately
- [x] Show song details and next/previous controls on the lock screen
- [x] Repair Dependabot automation
- [x] Make nightly Xcode 27 UI failures visible
- [ ] Automate TestFlight uploads and build numbers
- [x] End server sessions at sign-out
- [x] Enable GitHub security features
- [x] Load large libraries in pages
- [x] Cache artwork
- [x] Make player and app-state logic easier to test
- [x] Search as you type, with suggestions and recent searches before typing
- [x] Play the next episode automatically, with an off switch
- [x] Open the next episode, Home, and pages someone just visited without a wait
- [x] Send more films as the original file, also with subtitles or in another language
- [x] Remember language choices, and start in the device's language and regional version
- [x] Simple video quality choices
- [x] Album artwork in music
- [x] A music mini player on iPhone and iPad
- [x] Start from Beginning next to Resume
- [x] A press-and-hold menu on every title's picture
- [x] Remove titles from Continue Watching
- [x] Pictures of people, and everything else they're in
- [x] "Are you still watching?" and a sleep timer
- [x] Shuffle and repeat for music
- [x] One layout for lists, forms, messages, and library pictures on iPhone, iPad, and Apple TV

## App Store readiness

Work through the [MVP submission checklist](client-feature-checklist.md#mvp-app-store-submission-checklist)
in order and update it as work is verified.

- [ ] Stabilize required CI, including intermittent iPhone launch and Apple TV focus-test failures
  - iPhone test steps have a bounded timeout; the intermittent failures still need investigation
  - Capture failed UI test result bundles when available to help identify the remaining failures
  - Evaluate explicit iPhone simulator boot readiness across repeated CI runs; it is not yet a verified fix
  - Investigate the separate profile-cancellation UI test failure and its timing-sensitive authentication fixture
  - [x] Keep feature-branch pushes lightweight and enforce required validation on GitHub pull requests before merge
  - [x] Expose CI preparation, build, test, and bundle-check progress with phase timings and shared build output
  - [x] Rebalance the two iPhone test groups using measured durations without dropping tests
  - [x] Use faster runners for pull request UI tests, with nightly Xcode 27 simulator coverage
  - [x] Avoid repeating full validation after each merge
  - [x] Remove needless pauses from UI tests
  - [x] Start UI tests signed in when sign-in is not under test
  - [x] Organize iPhone UI tests by feature and rebalance the CI groups
  - [x] Speed up local validation and add focused test commands
  - [x] Run iPad-only UI tests nightly
  - [x] Restart a GitHub simulator that is stuck on its startup screen, and skip the slow system report after a failed test.
  - Verify end-to-end timing improvements and investigate remaining XCTest startup and teardown overhead
- [x] Make privacy and support information accessible before sign-in and under Profile on iPhone, iPad, and Apple TV
- [ ] Verify core workflows, layouts, and accessibility
  - Real-library simulator testing reproduced a playback artwork threading crash; a sendable callback restored picture and sound. Demo Mode supplies artwork for background/foreground UI regression testing. The user subsequently confirmed video playback on the physical iPhone in build 3.
  - Physical-iPhone diagnostics identified a separate audio-session configuration error before playback. The user confirmed video playback works in TestFlight build 3 with implicit audio routing; music, AirPlay, and Bluetooth still need real-device verification.
- [ ] Validate distribution signing, App Group capabilities, and complete store icon assets
  - [x] Use Cinewisp branding in the app, Demo Mode, and public support/privacy pages, with a shared iOS/Apple TV identifier for one listing
  - [x] Align project, target, scheme, module, folder, demo, and validation names with Cinewisp without changing Apple identifiers or saved-storage keys
  - [x] Configure and check consistent automatic signing and app/extension App Groups against shared storage
  - [x] Supply and check the iOS store icon, Apple TV home-icon layers at 1x/2x, and 1280×768 Apple TV store-icon layers
  - [x] Supply and check the Top Shelf pictures and the extension's required `arm64` capability, which App Store Connect validation rejected as missing; signed builds of both apps then passed Apple's validation. Both pictures come in 4K size too, after App Store Connect noted the missing wide one (ITMS-90471)
  - [x] Verify the registered shared app identifier and one Cinewisp App Store Connect record covering iOS and tvOS
  - [x] Register the corrected `.topshelf` extension and verify its saved shared App Group association; leave the unused old identifier unchanged
  - [x] Verify a usable Apple Distribution identity and signed local App Store exports for both platforms, including Apple TV/Top Shelf signatures, profiles, and signed App Group entitlements
  - Device-free Apple TV distribution archiving requires manually managed App Store profiles and temporary manual signing settings; keep the repository's automatic signing defaults
  - Do not upload from an unsigned Apple TV archive: a tested export omitted signed App Group entitlements despite reporting success; inspect signed entitlements and embedded profiles
  - Apple TV prerelease builds under the former `.tv` identifier do not automatically migrate private settings/default Keychain access; sign in again in the unified build
  - [ ] Review the resized Apple TV store artwork in App Store Connect and verify physical Apple TV icon/Top Shelf rendering
- [ ] Sign and upload distribution builds and test them on physical devices through TestFlight
  - [x] Verify the iOS 1.0 (1) upload and completed TestFlight processing
  - [x] Upload iOS 1.0 (3) with the audio-session correction; the user confirmed video plays on the physical iPhone
  - [x] Upload iOS and Apple TV 1.0 (136) with the shared compact style and design review
  - [x] Upload iOS and Apple TV 1.0 (139) with the new Home and video players
  - iPad and Apple TV physical-device testing remain incomplete
- [x] Complete privacy disclosures, store metadata, and App Review access
- [x] Publish iPhone and iPad version 1.0 in the App Store
- [ ] Publish the Apple TV version, which Apple is still reviewing
