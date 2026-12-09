# Recommended Features

This document is the short, prioritized product roadmap for EasyFin. For detailed implementation tasks and exit criteria, see [client-feature-checklist.md](client-feature-checklist.md).

## Completed

- [x] Manual server address entry and Jellyfin default-port fallback
- [x] Local UDP discovery with bounded HTTP fallback
- [x] Saved servers
- [x] Username/password login and Quick Connect
- [x] Keychain session storage
- [x] Grandma-friendly connection flow
- [x] Apple TV-specific cinematic onboarding
- [x] Library and search browsing
- [x] Jellyfin PlaybackInfo and AVPlayer device-profile negotiation
- [x] Direct play, direct stream, remux, and transcode selection
- [x] Resume position and playback start/progress/stop reporting

## Next: Playback controls

- [x] Audio-track selection
- [x] Subtitle-track selection
- [x] Saved subtitle appearance presets
- [x] Playback speed
- [x] Chapters and Trickplay thumbnail scrubbing
- [x] Skip intro and skip credits
- [x] AirPlay and Picture-in-Picture
- [x] Control Center and Now Playing controls

## Home and discovery

- [x] Continue Watching
- [x] Next Up
- [x] Recently Added, recommended titles, and collection rails
- [x] Watched/unwatched and favorite controls
- [x] First-class season and episode navigation
- [x] Genre/studio browsing, collections, cast, and similar-title details
- [x] Sort and watched/favorite/genre/studio/year filters
- [x] Multi-user and multi-server switching

## Apple TV polish

- [ ] Quick Connect as the complete default login flow
- [x] tvOS Top Shelf Continue Watching and Next Up
- [x] Siri Remote playback, seeking, timeline, and focus feedback
- [x] Frame-rate matching, next-episode prompts, and reconnect status
- [x] Large profile and server tiles
- [ ] Poster-wall home screen

## Clear interface and navigation

- [x] Home, Browse, My Lists, Search, and Profile destinations
- [x] iPad sidebar and Apple TV Browse/Back navigation with fixtures
- [ ] Visible item actions and inline list creation
- [x] Unified loading, empty, and retry states
- [x] Recognizable device names for Quick Connect approval and the server's device list
- [ ] Plain explanation for servers that have not finished first-time setup
- [ ] Verify Apple TV focus and Back behavior across all screens and player panels
- [x] VoiceOver card summaries
- [ ] Verify Dynamic Type and 44-point touch targets for primary navigation and item actions
- [x] Verify iPad profile switching with test fixtures

## Differentiating features

- [x] Playlists with create, rename, delete, ordering, and queue playback
- [x] Fixture-tested artist, album, and song browsing with a simple music player and queue
- [x] Verify Jellyfin 10.11.6 music playback, transcoding, and automatic queue advancement on iOS and tvOS simulators
- [x] Restore sign-in compatibility with Jellyfin 12.4.0
- [ ] Music lyrics and Instant Mix
- [ ] Live TV, guide, DVR, and recordings
- [ ] SyncPlay
- [ ] Remote subtitle search

## Offline and resilience

- [ ] Downloads with storage controls
- [ ] Background transfer progress and retry
- [ ] Offline playback and resume synchronization
- [ ] Offline caching and metered-network preferences

## Recommended next milestone

Explain servers that have not finished first-time setup, remove access tokens from artwork links, then continue the remaining navigation and music improvements.
