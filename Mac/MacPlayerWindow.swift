import CinewispCore
import SwiftUI

/// The window with the video. It closes with the video, and closing it ends the video unless a TV shows it.
struct MacPlayerWindow: View {
    @Environment(AppState.self) private var appState
    let model: MacPlayerModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let controller = appState.nowPlaying.playback, !controller.isMusic {
                MacPlayerView(model: model, controller: controller)
                    .id(ObjectIdentifier(controller))
                    .navigationTitle(controller.item.name) // swiftlint:disable:this shared_titles
            }
        }
        // Players are always dark, whatever the Mac uses elsewhere.
        .environment(\.colorScheme, .dark)
        .focusedSceneValue(\.isPlayerWindow, true)
        .onDisappear {
            if appState.nowPlaying.isPlayerPresented {
                appState.nowPlaying.closePlayer()
            }
        }
    }
}

private struct MacPlayerView: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @State private var showsControls = true
    @State private var scrubSeconds: Double?
    /// Counts movements of the pointer, so each one gives more time before the controls step aside.
    @State private var movements = 0
    @State private var isOverControls = false
    @State private var window: NSWindow?
    @State private var isFullScreen = false
    @State private var swipe = SkipSwipe()
    let model: MacPlayerModel
    @Bindable var controller: PlaybackController

    var body: some View {
        ZStack {
            if let message = controller.errorMessage {
                problem(message)
            } else {
                video
                if showsControls {
                    shade
                }
                center
                VStack(spacing: Style.spacing) {
                    titleBar
                    Spacer(minLength: 0)
                    if scrubSeconds == nil, controller.shownWait == nil || controller.autoplayEpisode != nil {
                        PlaybackPrompts(controller: controller)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    controls
                        .opacity(areControlsVisible ? 1 : 0)
                        .allowsHitTesting(areControlsVisible)
                        .accessibilityHidden(!areControlsVisible)
                }
                .padding(Style.margin)
            }
        }
        .foregroundStyle(.white)
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.2), value: areControlsVisible)
        .background(WindowReader(window: $window))
        .onContinuousHover { phase in
            switch phase {
            case .active: pointerMoved()
            case .ended: if canHide { showsControls = false }
            }
        }
        .onWindowEvents(.scrollWheel) { event, _ in follow(event) }
        .onChange(of: window) { prepareWindow() }
        .onChange(of: pictureSize) { fitWindow() }
        .onChange(of: areControlsVisible) { _, isVisible in
            // In full screen, the system takes care of them.
            if !isFullScreen { window?.fadeButtons(isVisible: isVisible) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { noteFullScreen($0, true) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { noteFullScreen($0, false) }
        .onChange(of: controller.player, initial: true) { [controller] _, player in
            model.use(player)
            controller.hasPicture = { [picture = model.picture] in picture.isVisible }
            model.picture.onFloat = { [weak controller] in controller?.isFloating = $0 }
        }
        .onChange(of: controller.isPlaying) { showsControls = true }
        .task {
            guard controller.player == nil else { return }
            await Task { await controller.prepare() }.value
        }
        .task(id: "\(movements)-\(canHide)") {
            guard canHide else { return }
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            showsControls = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
        .popup(isPresented: $controller.isFindingSubtitles) {
            FindSubtitlesView(controller: controller)
        }
    }

    // MARK: Picture

    @ViewBuilder
    private var video: some View {
        ZStack {
            if controller.simulation != nil {
                Style.artworkBackground
            } else {
                VideoPictureView(picture: model.picture)
                    .accessibilityHidden(true)
            }
            if controller.isOnTelevision {
                Color.black
                    .overlay {
                        AuthenticatedArtworkImage(
                            client: controller.client, item: controller.item, type: "Backdrop", maxWidth: Style.scenePictureWidth
                        )
                        .opacity(0.5)
                    }
                    .clipped()
                    .accessibilityHidden(true)
            }
            if let text = controller.subtitleText {
                DrawnSubtitlesView(
                    text: text,
                    appearance: controller.subtitleAppearance,
                    pictureSize: pictureSize,
                    isRaised: areControlsVisible
                )
            }
        }
        .contentShape(Rectangle())
        // As in every other video window on a Mac.
        .onTapGesture(count: 2) { window?.toggleFullScreen(nil) }
        .gesture(WindowDragGesture())
        .allowsWindowActivationEvents(true)
    }

    private var pictureSize: CGSize { controller.player?.currentItem?.presentationSize ?? .zero }

    @ViewBuilder
    private var center: some View {
        if controller.player == nil || controller.isBuffering || controller.shownWait != nil {
            VStack(spacing: Style.spacing) {
                ProgressView()
                    .controlSize(.large)
                    .accessibilityLabel("Getting the video ready")
                PlaybackWaitView(controller: controller)
            }
        } else if controller.isOnTelevision {
            Label("Playing on \(controller.televisionName ?? "your TV")", systemImage: "tv")
                .font(.title2.bold())
        }
    }

    private var shade: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.6), location: 0),
                .init(color: .clear, location: 0.25),
                .init(color: .clear, location: 0.6),
                .init(color: .black.opacity(0.8), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .allowsHitTesting(false)
    }

    // MARK: Controls

    private var areControlsVisible: Bool { showsControls || !canHide }

    private var canHide: Bool {
        controller.isPlaying && !controller.isBuffering && scrubSeconds == nil && !isOverControls
            && !controller.isOnTelevision && !isVoiceOverOn && controller.player != nil
    }

    private func pointerMoved() {
        showsControls = true
        movements += 1
    }

    private var titleBar: some View {
        VStack(spacing: 0) {
            Text(controller.item.name)
                .font(.headline)
            if let episode = controller.item.episodeLabel {
                Text(episode)
                    .font(.subheadline)
                    .accessibilityLabel(controller.item.spokenEpisodeLabel ?? episode)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .opacity(areControlsVisible ? 1 : 0)
        .allowsHitTesting(false)
    }

    private var controls: some View {
        VStack(spacing: Style.tightSpacing) {
            if controller.duration > 0 {
                HStack(spacing: Style.spacing) {
                    Text(PlaybackTime.text(shownSeconds))
                        .accessibilityIdentifier("elapsedTime")
                    PlaybackScrubber(controller: controller, scrubSeconds: $scrubSeconds)
                    Text("-" + PlaybackTime.text(controller.duration - shownSeconds))
                        .accessibilityLabel("\(SpokenTime.text(seconds: controller.duration - shownSeconds)) left")
                }
                .font(.callout.monospacedDigit())
            }
            ZStack {
                HStack(spacing: Style.rowSpacing) {
                    volume
                    Spacer()
                    choices
                }
                HStack(spacing: Style.sectionSpacing) {
                    button("10 Seconds Back", systemImage: "gobackward.10") { controller.skip(by: -MacPlayerModel.skipSeconds) }
                    button(
                        controller.isPlaying ? "Pause" : "Play",
                        systemImage: controller.isPlaying ? "pause.fill" : "play.fill",
                        isLarge: true
                    ) { controller.togglePlayback() }
                        .accessibilityIdentifier("playPauseButton")
                    button("10 Seconds Forward", systemImage: "goforward.10") { controller.skip(by: MacPlayerModel.skipSeconds) }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .buttonStyle(.plain)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .onHover { isOverControls = $0 }
    }

    private var shownSeconds: Double { scrubSeconds ?? controller.currentPlaybackSeconds }

    private var volume: some View {
        HStack(spacing: Style.tightSpacing) {
            button(
                model.isMuted ? "Turn Sound On" : "Mute",
                systemImage: model.isMuted || model.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill"
            ) { model.toggleMuted() }
            Slider(value: Binding(get: { model.isMuted ? 0 : model.volume }, set: { model.setVolume($0) }), in: 0...1) {
                Text("Volume")
            }
            .labelsHidden()
            .controlSize(.small)
            .tint(.white)
            .frame(width: Style.volumeWidth)
        }
    }

    @ViewBuilder
    private var choices: some View {
        if !controller.playbackContext.chapters.isEmpty {
            menu("Chapters", systemImage: "list.bullet") { ChapterChoices(controller: controller) }
        }
        if controller.offersSubtitles {
            menu("Subtitles", systemImage: "captions.bubble") {
                SubtitlesMenu(controller: controller, changesSize: !controller.isOnTelevision)
            }
            .accessibilityIdentifier("subtitlesButton")
        }
        // One language is nothing to choose from.
        if let plan = controller.playbackPlan, plan.audioTracks.count > 1 {
            menu("Audio", systemImage: "person.wave.2") { AudioChoices(controller: controller) }
                .accessibilityIdentifier("audioButton")
        }
        PlaybackOptionsMenu(controller: controller, showsName: false)
            .help("Speed, quality, and sleep timer")
            .fixedSize()
        AirPlayButton(player: controller.player)
            .frame(width: Style.iconButtonSize, height: Style.iconButtonSize)
            .help("Play on a TV")
            .accessibilityLabel("Play on a TV")
        if model.picture.canFloat, !controller.isOnTelevision {
            button("Small Window", systemImage: "pip.enter") { model.picture.toggleFloatingWindow() }
        }
        button(
            isFullScreen ? "Leave Full Screen" : "Full Screen",
            systemImage: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
        ) { window?.toggleFullScreen(nil) }
    }

    private func menu(_ title: String, systemImage: String, @ViewBuilder content: () -> some View) -> some View {
        Menu(content: content) {
            Label(title, systemImage: systemImage).playerControl()
        }
        .fixedSize()
        .help(title)
    }

    private func button(
        _ title: String, systemImage: String, isLarge: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(isLarge ? .largeTitle : .title2)
                .tapTarget()
        }
        .help(title)
    }

    private func problem(_ message: String) -> some View {
        MessageView(controller.errorTitle, systemImage: "exclamationmark.triangle", message: message) {
            Button {
                Task { await controller.prepare() }
            } label: {
                Text("Try Again").actionLabel(fillsRow: true)
            }
            .prominentButton()
            if controller.offersLowerQuality {
                LowerQualityButton(controller: controller, fillsMessage: true)
            }
            if controller.problem == .partMissing {
                Button {
                    Task { await controller.skipAhead() }
                } label: {
                    Text("Skip Ahead").actionLabel(fillsRow: true)
                }
                .quietButton()
            }
            Button {
                dismissWindow(id: CinewispMacApp.playerWindow)
            } label: {
                Text("Close").actionLabel(fillsRow: true)
            }
            .quietButton()
        }
    }

    // MARK: Swiping

    /// Two fingers move through the video, as in QuickTime Player.
    private func follow(_ event: NSEvent) -> Bool {
        guard controller.duration > 0, controller.errorMessage == nil else { return false }
        switch event.phase {
        case .began:
            swipe = SkipSwipe(from: controller.currentPlaybackSeconds, duration: controller.duration)
        case .changed:
            // The same direction whichever way someone's pages scroll.
            let direction = event.isDirectionInvertedFromDevice ? 1.0 : -1.0
            swipe.move(x: event.scrollingDeltaX * direction, y: event.scrollingDeltaY)
            guard let seconds = swipe.seconds else { return true }
            scrubSeconds = seconds
            Task { await controller.loadPreview(at: seconds) }
        case .ended, .cancelled:
            if let seconds = swipe.seconds {
                if event.phase == .ended {
                    controller.seek(to: seconds)
                }
                scrubSeconds = nil
            }
            swipe = SkipSwipe()
        default:
            // A mouse wheel, or what a trackpad adds after the fingers left.
            return false
        }
        return true
    }

    // MARK: Window

    private func prepareWindow() {
        guard let window else { return }
        window.backgroundColor = .black
        window.collectionBehavior.insert(.fullScreenPrimary)
        // The system only does this for windows that open again by themselves.
        window.setFrameAutosaveName(CinewispMacApp.playerWindow)
        isFullScreen = window.styleMask.contains(.fullScreen)
        fitWindow()
    }

    /// Gives the window the shape of the video, so there are no bars around it.
    private func fitWindow() {
        guard let window, pictureSize.width > 0, pictureSize.height > 0 else { return }
        window.contentAspectRatio = pictureSize
        guard !window.styleMask.contains(.fullScreen) else { return }
        let width = window.frame.width
        let height = width * pictureSize.height / pictureSize.width
        window.setFrame(
            CGRect(x: window.frame.minX, y: window.frame.maxY - height, width: width, height: height),
            display: true,
            animate: true
        )
    }

    private func noteFullScreen(_ notification: Notification, _ value: Bool) {
        guard let changed = notification.object as? NSWindow, changed === window else { return }
        isFullScreen = value
        changed.fadeButtons(isVisible: true)
    }
}

extension NSWindow {
    /// Fades the bar that holds the close button. macOS ignores Command-W while that button itself is transparent.
    func fadeButtons(isVisible: Bool) {
        standardWindowButton(.closeButton)?.superview?.animator().alphaValue = isVisible ? 1 : 0
    }
}

struct ChapterChoices: View {
    let controller: PlaybackController

    var body: some View {
        let current = controller.playbackContext.chapter(at: controller.currentPlaybackSeconds)
        ForEach(controller.playbackContext.chapters) { chapter in
            ChoiceButton(title: chapter.name, detail: PlaybackTime.text(chapter.seconds), isSelected: chapter == current) {
                controller.seek(to: chapter.seconds)
            }
        }
    }
}

/// Finds the window that a view is in.
private struct WindowReader: NSViewRepresentable {
    @Binding var window: NSWindow?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        Task { @MainActor in window = view.window }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
