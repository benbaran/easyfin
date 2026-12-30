# Where code belongs

One page to read before adding a file. The folder decides which apps get a file, because Xcode follows the folders: save the file in the right one, and nothing in the project has to change.

## Choose the folder

Start at the top and stop at the first line that fits.

| What you are adding | Where it goes |
| --- | --- |
| Talking to the media server, what its answers mean, saved settings, or any rule that needs no screen | `Sources/CinewispCore/`, with its test in `Tests/CinewispCoreTests/` |
| A screen, a model, or playback that every device uses | `Shared/`, in the folder of its feature |
| Something iPhone, iPad, and Apple TV share, but the Mac does differently | `iOSAndTV/` |
| Something only one device has | `iOS/`, `tvOS/`, or `Mac/` |
| Colors, spacing, buttons, rows, and popups | `Shared/Design/`, or `Sizes.swift` and `ScreenParts.swift` in a device's folder when only the measurements differ |
| What Demo Mode and the UI tests show | `Shared/Demo/` |
| A build setting | `Config/`, in `Shared.xcconfig` unless only one device or only debug builds need it |

If two devices differ in a line or two, keep one file and use `#if os(...)`. If they differ in how a screen is laid out, write a screen for each and share the model.

## Keep these apart

- **Screens** show things and pass on what someone chose. They don't talk to the server.
- **Models** (`HomeModel`, `TitlePageModel`, `PlaylistsModel`) load, save, and decide. Each belongs to one feature, and has tests that need no screen.
- **`AppState`** creates the models and connects them. A new feature gets its own model, not more code in `AppState`.
- **`CinewispCore`** knows nothing about SwiftUI or which device it runs on.
- **The three video players** stay separate. iPhone, Apple TV, and Mac each have their own controls, and `PlaybackController` holds what they share.

## Demo Mode and UI tests

They use the same code as everyone else. `SampleServer` answers the app's requests in place of a media server, so a new request needs an answer in `SampleLibrary+Answers.swift`. Don't ask whether it's Demo Mode in a screen or model. `Simulation` covers the few things a simulator can't do, such as play a real video or use AirPlay.

## When a file grows

The automatic checks stop a file at 600 lines, a type at 500, a function at 110, and a line at 160 characters. Tests may have files of 800 lines and types of 750. At a limit, split by purpose rather than raising it:

- Move a part of a screen that needs little from the rest into a view of its own.
- Move a job with its own state into its own type, as `PlaybackPreviews` and `DrawnSubtitles` are.
- Otherwise use an extension in a file named for what it does, such as `PlaybackController+Queue.swift`.

Name a file after the main type inside it, so searching for either finds both.
