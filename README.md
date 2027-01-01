# Cinewisp

[![Build](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fbenbaran%2Feasyfin%2Fbadges%2Fbuild.json)](https://github.com/benbaran/easyfin/actions/workflows/validation.yml?query=branch%3Amain)
[![Tests](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fbenbaran%2Feasyfin%2Fbadges%2Ftests.json)](https://github.com/benbaran/easyfin/actions/workflows/validation.yml?query=branch%3Amain)
[![Core coverage](https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fbenbaran%2Feasyfin%2Fbadges%2Fcoverage.json)](https://github.com/benbaran/easyfin/actions/workflows/validation.yml?query=branch%3Amain)

A Jellyfin app for iPhone, iPad, and Apple TV that anyone in the house can use. Written in Swift and SwiftUI, without any third-party packages.

**[Get Cinewisp on the App Store](https://apps.apple.com/app/id6851402314)** for iPhone and iPad. The Apple TV and Mac versions are waiting for Apple's review.

<p>
<img src="docs/images/iphone-home.jpg" width="190" alt="Home on an iPhone: a large picture with a Resume button, then what to continue watching and what's next">
<img src="docs/images/iphone-show.jpg" width="190" alt="A show's page on an iPhone, with one Play button and its episodes">
<img src="docs/images/iphone-movie.jpg" width="190" alt="A movie's page on an iPhone, with buttons for watched, favorite, playlist, and download">
<img src="docs/images/iphone-movies.jpg" width="190" alt="A library of movies on an iPhone, as a grid of posters">
</p>
<p>
<img src="docs/images/ipad-home.jpg" width="770" alt="Home on an iPad, with a sidebar">
</p>

## What it does

- **Connects by itself.** It finds the library on your Wi-Fi and signs in with a password or a short code. An iPhone can set up an Apple TV by scanning it.
- **Plays nearly everything.** It plays the original file when the device can, and asks the server to convert only what it can't. Subtitles and languages change without starting over, and AirPlay, Picture in Picture, chapters, and preview pictures work.
- **Goes along.** Movies, episodes, and whole seasons can be downloaded to iPhone and iPad, and what you watched is sent home later.
- **Brings people in.** One link invites someone to your library, and everyone has their own profile.
- **Belongs on each device.** There's a widget, Siri and Spotlight, the Apple TV's Top Shelf, and a Mac app with its own windows and menus instead of a stretched iPad app.
- **Keeps to itself.** No tracking and no servers in between: the app talks to your library and to the App Store. See the [privacy policy](https://benbaran.github.io/easyfin/privacy.html).

It needs Jellyfin 10.9 or later, and iOS, iPadOS, or tvOS 17, or macOS 15. Live TV isn't supported yet. [The checklist](docs/client-feature-checklist.md) lists everything that's done and planned.

## Try it without a server

With Xcode 27.2 or later:

```sh
make demo       # on a simulated iPhone
make demo-mac   # on this Mac
```

Demo Mode works like the real app, but a pretend server inside debug builds answers it with sample titles. Playing is simulated.

## Build and test

Open [Cinewisp.xcodeproj](Cinewisp.xcodeproj), choose `Cinewisp`, `CinewispTV`, or `CinewispMac`, and run.

```sh
brew bundle          # development tools
make install-hooks   # keeps you from pushing to main by mistake
make test            # lint, core tests, and script checks
make ui-test         # iPhone UI tests
```

Every pull request has to pass the tests on iPhone, Apple TV, and Mac. [Testing and validation](docs/development.md) explains what runs where, and [Releasing](docs/releasing.md) covers versions, purchases, signing, and uploads.

## How it's organized

| Folder | What's in it |
| --- | --- |
| `Core/` | The `CinewispCore` package: talking to Jellyfin, and every rule that needs no screen |
| `Shared/` | Screens, models, and playback for every device, in a folder for each feature |
| `iOSAndTV/` | What iPhone, iPad, and Apple TV have in common, but not the Mac |
| `iOS/`, `tvOS/`, `Mac/` | What belongs to one device |
| `Widget/`, `TopShelf/` | The extensions |
| `Tests/` | `Core/` and `App/` mirror the code they check, and `UI/` has a folder for each device |
| `Config/` | Build settings, including the version |

Screens show what models say, models decide, and only `Core/` knows how Jellyfin works. [Where code belongs](docs/where-code-belongs.md) has the details, and the [Mac app's design](docs/mac-app-design.md) explains what is different there.

The app used to be called EasyFin. This repository's address, the bundle identifiers, and some saved settings still have that name, so that updates and links keep working.

## Questions and problems

[Report a problem](https://github.com/benbaran/easyfin/issues/new/choose), or see [help for using the app](https://benbaran.github.io/easyfin/#support). Please report security problems [privately](.github/SECURITY.md).

## License

Copyright © 2026 Ben Baran. All rights reserved. The code is public so that anyone can read it and see how the app works. [The notice](LICENSE) says what that means.

The pictures show [Blender Studio's open films](https://studio.blender.org/films/), shared under Creative Commons Attribution licenses. Cinewisp isn't made by or connected to the Jellyfin project.
