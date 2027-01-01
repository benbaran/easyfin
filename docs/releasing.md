# Releasing

How a version gets from `main` to people. Nothing is sent to App Review without the owner's decision.

## Versions and release notes

The version is set once, as `MARKETING_VERSION` in `Config/Shared.xcconfig`, and shared by every app and extension. Local builds use build number 1. Builds for TestFlight use `Scripts/build-number.sh`, which counts the changes on `main`, so numbers only grow and can be traced to a commit.

After an upload, `Scripts/publish-release.sh VERSION BUILD` tags the commit (for example, `v1.0-120`) and publishes a GitHub prerelease that lists the pull requests since the one before, without dependency updates.

## Free trial and purchase

The app is free to download. The first time someone plays something, it offers a 30-day trial, and afterwards a single purchase. Both belong to the shared App Store record, so they're meant to work on every device:

| Reference name | Product ID | Type | Price | Family Sharing |
| --- | --- | --- | --- | --- |
| 30-day Trial | `io.github.benbaran.easyfin.trial` | Non-Consumable | Free | Off |
| Full App | `io.github.benbaran.easyfin.full` | Non-Consumable | $1.99 | On |

Apple asks for this setup, including the name of the trial, in [App Review Guideline 3.1.1](https://developer.apple.com/app-store/review/guidelines/#in-app-purchase). The app shows the price from the App Store. While either product is missing, or the App Store can't be reached, the trial isn't offered and everything plays.

Real purchases can only be checked with a Sandbox Apple Account or a TestFlight build, where they cost nothing.

## Seeing what's hard to reach

Start a debug build with these:

| Launch arguments | What it shows |
| --- | --- |
| `-demo-mode` | Demo Mode, in the last days of a trial |
| `-demo-mode -demo-on-tv` | The player while a TV shows the video. Simulators can't use AirPlay |
| `-ui-testing -ui-testing-signed-in -ui-testing-trial-new` | The offer to start the trial |
| `-ui-testing -ui-testing-signed-in -ui-testing-trial-ended` | The offer after the trial |
| …and `-ui-testing-purchases-blocked` | Purchases that are turned off on the device |
| …and `-ui-testing-purchases-unfinished` | A trial that doesn't start |

## Signing

Every target signs automatically with the same team while developing. Apps for the App Store are signed by hand with an Apple Distribution certificate and these **App Store Connect** profiles:

| Target | Identifier | Profile |
| --- | --- | --- |
| `Cinewisp` | `io.github.benbaran.easyfin` | `Cinewisp iOS App Store` |
| `CinewispWidget` | `io.github.benbaran.easyfin.widget` | `Cinewisp Widget App Store` |
| `CinewispTV` | `io.github.benbaran.easyfin` | `Cinewisp EasyFinTV App Store` |
| `CinewispTopShelf` | `io.github.benbaran.easyfin.topshelf` | `Cinewisp EasyFinTopShelf App Store` |
| `CinewispMac` | `io.github.benbaran.easyfin` | `Cinewisp Mac App Store` |

- The iPhone and Apple TV apps and their extensions share the App Group `group.io.github.benbaran.easyfin`. A profile has to be renewed after its identifier gets the group.
- The Mac app is sandboxed and may only connect to a library and hear from one. Its package also needs a Mac Installer Distribution certificate.
- Two profiles keep the app's old name. Nobody sees it, and renaming them would only mean making new ones.

To build and check a signed package without uploading it:

```sh
bash Scripts/archive-for-testflight.sh ios /path/to/output   # or tvos, or macos
```

The script signs with settings of its own, so leave the repository's automatic signing as it is. It also checks what was really signed, because exporting an unsigned Apple TV archive once reported success but left out the App Group.

## Uploading

The **TestFlight** workflow, started by hand from the Actions tab, builds `main` for iPhone, iPad, and Apple TV, checks the signed apps, uploads them, and publishes release notes. Mac packages are still uploaded from a Mac. The workflow needs this once:

1. Create the profiles above in the Apple Developer account.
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

Then delete the exported `.p12` file. Never put these files in the repository.

## What the release check covers

`make validate-release` checks settings, icons, and pictures, then builds unsigned Release archives for iPhone, Apple TV, and Mac, and checks their identifiers, names, and SDK, and that they don't contain the sample library. For only the settings, run `ruby Scripts/validate-release-configuration.rb "$PWD"`. Neither checks certificates or profiles.

App Store Connect rejects the Apple TV app without the wide Top Shelf picture, or if the Top Shelf extension doesn't require `arm64`, so the check covers both.

### Privacy manifests

The apps and extensions declare why they use certain Apple APIs, and `make validate` checks that every use in the source is declared and that the built apps contain the declarations:

- `CA92.1` for the app's own settings, and `1C8F.1` for what it shares with its extensions.
- `E174.1`, because the iPhone app checks for free space before a download.
- `C617.1`, because the picture cache removes its oldest files first.

They don't replace App Store Connect's privacy questions. See [Apple's guidance](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files).

## The website

`docs/` is also the website, published by GitHub Pages from `main`. App Store Connect uses its [support page](https://benbaran.github.io/easyfin/#support) and [privacy policy](https://benbaran.github.io/easyfin/privacy.html), so they have to stay at these addresses. In the app, they're under Help & Privacy.
