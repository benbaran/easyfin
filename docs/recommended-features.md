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
- [ ] Subtitle appearance settings
- [ ] Playback speed
- [ ] Chapters and Trickplay thumbnail scrubbing
- [ ] Skip intro and skip credits
- [ ] AirPlay and Picture-in-Picture
- [ ] Control Center and Now Playing controls

## Home and discovery

- [ ] Continue Watching
- [ ] Next Up
- [ ] Latest and recommended content
- [ ] Watched/unwatched and favorite controls
- [ ] First-class seasons and episodes navigation
- [ ] Collections, genres, studios, cast, and similar titles
- [ ] Multi-user and multi-server switching

## Apple TV polish

- [ ] Quick Connect as the complete default login flow
- [ ] tvOS Top Shelf
- [ ] Frame-rate matching
- [ ] Large profile and server tiles
- [ ] Poster-wall home screen

## Differentiating features

- [ ] Playlists
- [ ] Music, artists, albums, lyrics, and Instant Mix
- [ ] Live TV, guide, DVR, and recordings
- [ ] SyncPlay
- [ ] Remote subtitle search

## Offline and resilience

- [ ] Downloads with storage controls
- [ ] Background transfer progress and retry
- [ ] Offline playback and resume synchronization
- [ ] Offline caching and metered-network preferences

## Recommended next milestone

Implement **audio/subtitle selection together with a Continue Watching home rail**. This builds on the newly reliable playback core while creating a clear improvement to everyday use.
