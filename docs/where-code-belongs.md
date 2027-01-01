# Where code belongs

One page to read before adding a file. The folder decides which apps get a file, because Xcode follows the folders: save the file in the right one, and nothing in the project has to change.

## Choose the folder

Start at the top and stop at the first line that fits.

| What you are adding | Where it goes |
| --- | --- |
| Talking to the media server, what its answers mean, saved settings, or any rule that needs no screen | `Core/`, with its test in `Tests/Core/` |
| A screen, a model, or playback that every device uses | `Shared/`, in the folder of its feature |
| Something iPhone, iPad, and Apple TV share, but the Mac does differently | `iOSAndTV/` |
| Something only one device has | `iOS/`, `tvOS/`, or `Mac/` |
| Colors, spacing, buttons, rows, and popups | `Shared/Design/`, or `Sizes.swift` and `ScreenParts.swift` in a device's folder when only the measurements differ |
| What Demo Mode and the UI tests show | `Shared/Demo/` |
| A build setting | `Config/`, in `Shared.xcconfig` unless only one device or only debug builds need it |

If two devices differ in a line or two, keep one file and use `#if os(...)`. If they differ in how a screen is laid out, write a screen for each and share the model.

## Name it

Folders say what is inside, without the name of the app: `Widget/`, `Core/`, `Tests/App/`. Targets and modules begin with `Cinewisp`, because their names also appear where nothing else says which app they belong to: in Xcode's lists, crash reports, and GitHub's checks.

| Target | Folder |
| --- | --- |
| `CinewispCore` | `Core/` |
| `CinewispWidget`, `CinewispTopShelf` | `Widget/`, `TopShelf/` |
| `CinewispCoreTests`, `CinewispServerTests` | `Tests/Core/`, `Tests/Server/` |
| `CinewispTests`, `CinewispMacTests` | `Tests/App/` |
| `CinewispUITests`, `CinewispTVUITests`, `CinewispMacUITests` | `Tests/UI/iOS/`, `Tests/UI/tvOS/`, `Tests/UI/Mac/` |

## Keep these apart

- **Screens** show things and pass on what someone chose. They don't talk to the server, and the automatic checks stop one that does. A long list names its `ItemSource`, and `ItemPager` loads it.
- **Models** (`HomeModel`, `TitlePageModel`, `PlaylistsModel`) load, save, and decide. Each belongs to one feature, and has tests that need no screen.
- **Asking the server** in a model goes through `account.ask`. It drops an answer that arrives after someone else's profile opened, so nobody sees another person's changes.
- **Saved choices** come from `appState.choices`. Demo Mode and tests have storage of their own, so nothing may open `UserDefaults.standard` by itself.
- **`AppState`** creates the models and connects them. A new feature gets its own model, not more code in `AppState`. `NowPlaying` knows what plays, and `OutsideRequests` handles links, Siri, and the widget.
- **`CinewispCore`** knows nothing about SwiftUI or which device it runs on.
- **The three video players** stay separate. iPhone, Apple TV, and Mac each have their own controls, and `PlaybackController` holds what they share.

## Demo Mode and UI tests

They use the same code as everyone else. `SampleServer` answers the app's requests in place of a media server, so a new request needs an answer in `SampleLibrary+Answers.swift`. Don't ask whether it's Demo Mode in a screen or model. `Simulation` covers the few things a simulator can't do, such as play a real video or use AirPlay.

## What to test in a model

Besides the usual path, test what goes wrong partway. `ProfileSwitchTests` has examples of the first, and `Gate` holds an answer back.

- The answer comes after someone else's profile opened, or after the list was changed.
- Someone taps twice.
- The library doesn't answer, or refuses.
- The device is full, or someone signs out.

## Where a test belongs

All tests are in `Tests/`. Inside `Core/` and `App/`, a test goes in the folder that has the same name as the folder of its code, and its file is named after the type it checks: `Shared/Library/HomeModel.swift` has `Tests/App/Library/HomeModelTests.swift`. `iOS/` holds what only iPhone and iPad have, `Mac/` what only the Mac has, and `Support/` holds helpers.

| What it checks | Where |
| --- | --- |
| A rule, or a request and what its answer means | `Tests/Core/`. The quickest tests, so start here. |
| What a model does | `Tests/App/`, which runs on iPhone and Mac. A test that needs the whole app follows `WholeAppTests`. |
| What someone sees and taps | `Tests/UI/`, in the folder of the device and a file for each feature. These are slow, so only for what no other test can see. |
| That a real Jellyfin server still answers as expected | `Tests/Server/`, every night or with `Scripts/test-real-server.sh` |
| What a main screen looks like | `PhotographUITests` on each device, every night. Add new main screens there. |

`StubServer` stands in for the media server in the first two, and each test has its own. Wait for something with `eventually`, show that something never happens with `stays`, and hold an answer back with `Gate`, instead of a fixed pause. A pause inside `StubServer` would hold up every other test. `MemoryDefaults` and `AppState.forTest` keep a test away from saved settings and from what other tests save.

## When a file grows

The automatic checks stop a file at 600 lines, a type at 500, a function at 110, and a line at 160 characters. Tests may have files of 800 lines and types of 750. At a limit, split by purpose rather than raising it:

- Move a part of a screen that needs little from the rest into a view of its own.
- Move a job with its own state into its own type, as `PlaybackPreviews` and `DrawnSubtitles` are.
- Otherwise use an extension in a file named for what it does, such as `PlaybackController+Queue.swift`.

Name a file after the main type inside it, so searching for either finds both.
