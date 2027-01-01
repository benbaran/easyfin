# Testing and validation

How changes are checked, here and on GitHub. To only try the app, see the [README](../README.md).

## While working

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

Apple TV UI tests need an available Apple TV simulator.

## Before merging

Pushing a branch runs nothing. The pull request runs everything that's required, and has to pass before it merges. To run most of it on this Mac:

```sh
make validate
```

It checks patch whitespace, runs SwiftLint, requires at least 85% line coverage for `CinewispCore`, runs the iPhone and Apple TV UI tests side by side on separate simulators, checks the privacy manifests in the built apps, builds the Mac app and its tests, and creates unsigned Release archives for iPhone, Apple TV, and Mac. It doesn't run the Mac's tests, because its UI tests move the pointer and type. Run those with `./Scripts/test-mac.sh`. The Keychain and UDP adapters are left out of the coverage, because they need a real device.

For only the Release archives, run `make validate-release`. It confirms that all three use the iOS, tvOS, or macOS 27 SDK or newer. It doesn't sign or upload them.

## On GitHub

| When | What runs |
| --- | --- |
| Every pull request | Lint, core tests, script checks, four groups of iPhone UI tests, Apple TV UI tests, the Mac's app and UI tests, one browse-and-play test with iOS 27, and Release archives |
| Every night, and when started by hand | The same UI tests with Xcode 27.2, plus iPad tests, the app's requests against the newest real Jellyfin server, and pictures of every main screen, kept for 30 days as `photographs-…` |
| Only documentation or the website changed | Patch whitespace and script checks. [The list of files](../Scripts/docs-only-changes.sh) decides this |

- Pull requests run UI tests on the `macos-15` runner with Xcode 16.4 and the iOS and tvOS 18.5 simulators, which is considerably faster than the Xcode 27 runner. Problems specific to iOS or tvOS 27 can therefore surface at night, after merging. Core checks and archives always use Xcode 27.2.
- The required `Validate iOS and Apple TV` check passes only when every job that applies succeeds.
- Merging to `main` doesn't validate again: a pull request has to pass while up to date with `main`, so the merged code is what was tested.
- New iPhone UI tests run in group 4 by themselves, along with the app tests in `CinewispTests`. The same app tests run first on the Mac, where they answer within minutes and report how much of the app's models they reach. Screens are left out of that number, because the UI tests check those.
- Building may take ten minutes, preparing a simulator eight, and testing twenty, or thirty-five for an iPhone group, because nightly runs use slower machines. Running out of time fails the check. Nothing is retried or skipped.
- When a UI job fails, its Xcode result bundle is kept for seven days, if there is one. The tests only use made-up content, so never put real sign-ins or server addresses in them.
- UI jobs build before starting a simulator. The other way around, Xcode sat idle for up to 224 seconds.

### Balancing the iPhone groups

The groups are listed in `Scripts/run-ui-tests.sh`. Keep the test step of each under twenty minutes in nightly runs, which take about twice as long as pull requests. In [five nightly-style runs](https://github.com/benbaran/easyfin/actions/runs/52942881232), the simulated iPhone started to take up to 2.5 GB of memory 26 to 30 minutes after it had started, and a machine with 7 GB can stand still for minutes then. Shorter groups make this rarer, but don't rule it out: [another run](https://github.com/benbaran/easyfin/actions/runs/52997536345) stood still after 12 and 14 minutes. What starts it isn't known. GitHub runs at most five of these macOS jobs at once, so more groups than needed only add waiting.

### Issues, badges, and dependencies

When nightly validation of `main` fails, GitHub Actions opens one issue linking to the run, and closes it after a nightly run passes.

Nightly runs, and manual runs on `main`, also update the badges at the top of this page. The build badge covers the release archives, the tests badge covers the core and UI tests, and the coverage badge covers `CinewispCore`. Their values are kept on the `badges` branch, which each run replaces.

Dependency automation and security reporting are documented in [.github/dependabot.yml](../.github/dependabot.yml) and [.github/SECURITY.md](../.github/SECURITY.md).
Open Dependabot pull requests are automatically configured for squash auto-merge after each merge to `main` and every four hours on weekdays. Stale Dependabot branches are asked to rebase so a fresh required validation run is performed before merge.

## Diagnostics

Failures that the app handles quietly, such as a request that didn't finish, are written to the device's own log and sent nowhere. Entries contain only the kind of request and error, never names, addresses, titles, or sign-in details. To read them, open Console on a Mac, select the device or simulator, and filter by the subsystem `io.github.benbaran.easyfin`. Use `Diagnostics` for new entries so they stay free of private details.

## Connecting during development

The connection screen searches for a server each time it opens and remembers servers it finds, even before sign-in. A temporarily unavailable server stays saved for another try but is not automatically selected. You can enter details instead while the search continues. Manual entry accepts a hostname, IP address with port, or full URL. Without `http://` or `https://`, a domain name is tried securely first, and a local name or IP address with HTTP. Apple allows HTTP only for IP addresses, `.local` names, and names without a dot, so a domain name needs HTTPS.

Finding a library by asking the whole network needs Apple's multicast entitlement. Without it, the app still looks for one at port 8096 of each address nearby.
