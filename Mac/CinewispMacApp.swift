import AppIntents
import CinewispCore
import SwiftUI

@main
struct CinewispMacApp: App {
    static let mainWindow = "main"
    static let playerWindow = "player"

    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var appState: AppState
    @State private var navigation = MacNavigation()
    @State private var player: MacPlayerModel

    init() {
        let appState = AppState.launch()
        _appState = State(initialValue: appState)
        _player = State(initialValue: MacPlayerModel(defaults: appState.choices.defaults))
        AppDependencyManager.shared.add(dependency: appState)
        delegate.nowPlaying = appState.nowPlaying
        if !Self.isRunningUnitTests {
            appState.purchases.start()
        }
        // The first reading takes a moment, so start before anything plays.
        _ = NetworkConditions.shared
    }

    var body: some Scene {
        Window(ClientIdentity.applicationName, id: Self.mainWindow) {
            if Self.isRunningUnitTests {
                EmptyView()
            } else {
                MacRootView(navigation: navigation)
                    .environment(appState)
                    .tint(Style.accent)
                    .frame(minWidth: 720, minHeight: 480)
            }
        }
        .defaultSize(width: 1_180, height: 760)
        .defaultLaunchBehavior(Self.isRunningUnitTests ? .suppressed : .automatic)
        .commands {
            MacCommands(appState: appState, navigation: navigation, player: player)
        }

        Window("Player", id: Self.playerWindow) {
            MacPlayerWindow(model: player)
                .environment(appState)
                .tint(Style.accent)
                .frame(minWidth: 480, minHeight: 270)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1_120, height: 630)
        // Nobody asked for a video when the app opens again.
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        Settings {
            MacSettingsView()
                .environment(appState)
                .tint(Style.accent)
        }
    }

    fileprivate static var isRunningUnitTests: Bool {
#if DEBUG
        NSClassFromString("XCTestCase") != nil
#else
        false
#endif
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var nowPlaying: NowPlaying?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Tests of the app's code need no window, so they stay out of the way.
        if CinewispMacApp.isRunningUnitTests {
            NSApp.setActivationPolicy(.prohibited)
        }
#if DEBUG
        // macOS has no launch setting for this, and tests leave the computer's own choice alone.
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-dark") {
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
#endif
    }

    /// Downloads and music go on without a window. The Dock icon opens it again.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// The library hears where someone stopped, so the video continues there on every device. Downloads go on
    /// without the app.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let nowPlaying, nowPlaying.playback != nil else { return .terminateNow }
        Task {
            await nowPlaying.stopBeforeQuitting()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
