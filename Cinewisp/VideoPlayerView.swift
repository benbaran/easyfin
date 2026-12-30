#if os(iOS)
import SwiftUI

/// A video with its controls, which step aside while it plays. A tap brings them back.
struct VideoPlayerView: View {
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlOn
    @State private var picture = VideoPicture()
    @State private var showsControls = true
    /// The moment under the finger while dragging along the timeline.
    @State private var scrubSeconds: Double?
    /// Counts presses, so each one gives the viewer more time before the controls step aside.
    @State private var presses = 0
    @State private var isWide = false
    @State private var lastTap: (side: Double, time: Date)?
    let controller: PlaybackController
    let close: () -> Void

    private static let skipSeconds = 10.0
    private static let doubleTapInterval = 0.35

    var body: some View {
        ZStack {
            video
            if let text = controller.subtitleText {
                DownloadedSubtitlesView(
                    text: text,
                    appearance: controller.subtitleAppearance,
                    pictureSize: picture.fillsScreen ? .zero : controller.player?.currentItem?.presentationSize ?? .zero,
                    isRaised: showsControls
                )
            }
            if showsControls {
                // Keeps the white controls readable over a bright picture.
                shade.ignoresSafeArea()
            }
            // Behind the controls, so it only receives taps that miss them.
            GeometryReader { geometry in
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tapped(at: $0.location.x / max(geometry.size.width, 1)) })
            }
            .environment(\.layoutDirection, .leftToRight)
            .ignoresSafeArea()
            .accessibilityHidden(true)
            if scrubSeconds == nil, controller.autoplayEpisode == nil {
                mainControls
                if controller.isBuffering || controller.shownWait != nil {
                    PlaybackWaitView(controller: controller)
                        .belowPlayerCenter()
                } else if controller.isOnTelevision {
                    Label("Playing on \(controller.televisionName ?? "your TV")", systemImage: "tv")
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .belowPlayerCenter()
                }
            }
            VStack(spacing: Style.spacing) {
                topBar
                Spacer(minLength: 0)
                // While the video waits, its explanation needs the room.
                if scrubSeconds == nil, controller.shownWait == nil || controller.autoplayEpisode != nil {
                    PlaybackPrompts(controller: controller)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                bottomBar
            }
            .padding(.horizontal)
            .padding(.vertical, Style.tightSpacing)
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.2), value: showsControls)
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
        .statusBarHidden(!showsControls)
        .persistentSystemOverlays(showsControls ? .automatic : .hidden)
        // Without its own container, the action below would belong to the first control instead.
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, close)
        .onChange(of: controller.player, initial: true) { _, player in
            if let player {
                picture.show(player)
                controller.hasPicture = { [picture] in picture.isVisible }
            }
        }
        .onChange(of: controller.isPlaying) { _, isPlaying in
            if !isPlaying {
                showsControls = true
            }
        }
        .task(id: hidingConditions) {
            guard hidingConditions.canHide else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            showsControls = false
        }
    }

    /// One tap shows or hides the controls right away. Another on the same side of the picture skips, and so does
    /// each one after that.
    /// - Parameter position: Where the tap was, from 0 on the left to 1 on the right.
    private func tapped(at position: Double) {
        let side: Double = position < 0.35 ? -1 : position > 0.65 ? 1 : 0
        let isRepeated = lastTap.map { $0.side == side && Date().timeIntervalSince($0.time) < Self.doubleTapInterval } ?? false
        lastTap = (side, Date())
        guard isRepeated, side != 0, controller.autoplayEpisode == nil else {
            showsControls.toggle()
            return
        }
        // The timeline shows how far the video moved.
        showsControls = true
        presses += 1
        controller.skip(by: side * Self.skipSeconds)
    }

    private struct HidingConditions: Equatable {
        let canHide: Bool
        let presses: Int
    }

    private var hidingConditions: HidingConditions {
        HidingConditions(
            canHide: showsControls && controller.isPlaying && !controller.isBuffering && scrubSeconds == nil
                && !controller.isOnTelevision && !isVoiceOverOn && !isSwitchControlOn,
            presses: presses
        )
    }

    @ViewBuilder
    private var video: some View {
        if AppState.samples != nil {
            Style.artworkBackground
                .ignoresSafeArea()
        } else {
            VideoPictureView(picture: picture)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        if controller.isOnTelevision {
            scene
        }
    }

    /// Fills this screen while a TV shows the video. The size comes from the screen, because a picture that fills it
    /// would stretch everything else.
    private var scene: some View {
        Color.black
            .overlay {
                AuthenticatedArtworkImage(
                    client: controller.client,
                    item: controller.item,
                    type: "Backdrop",
                    maxWidth: Style.scenePictureWidth
                )
                .opacity(0.5)
            }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    private var shade: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.75), location: 0),
                .init(color: .black.opacity(0.35), location: 0.3),
                .init(color: .black.opacity(0.35), location: 0.6),
                .init(color: .black.opacity(0.85), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .allowsHitTesting(false)
    }

    private var topBar: some View {
        HStack(alignment: .top, spacing: Style.spacing) {
            Button(action: close) {
                Label("Close player", systemImage: controller.isOnTelevision ? "chevron.down" : "xmark")
                    .playerControl()
            }
            .accessibilityHint(controller.isOnTelevision ? "The video keeps playing on the TV" : "")
            VStack(alignment: .leading, spacing: 0) {
                Text(controller.item.name)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if let episode = controller.item.episodeLabel {
                    Text(episode)
                        .font(.subheadline)
                }
                if AppState.samples != nil {
                    Text("Demo playback")
                        .font(.subheadline)
                }
            }
            .lineLimit(2)
            .frame(maxWidth: .infinity, minHeight: Style.iconButtonSize, alignment: .leading)
            AirPlayButton()
                .frame(width: Style.iconButtonSize, height: Style.iconButtonSize)
                .accessibilityLabel("Choose playback destination")
                .accessibilityIdentifier("airPlayButton")
        }
        // Very large text would leave no room for the video; menus and prompts still follow the text size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .modifier(SteppingAside(isShown: showsControls))
    }

    private var mainControls: some View {
        HStack(spacing: Style.sectionSpacing) {
            skipButton("10 seconds back", systemImage: "gobackward.10", seconds: -Self.skipSeconds)
                .keyboardShortcut(.leftArrow, modifiers: [])
                .modifier(SteppingAside(isShown: showsControls))
            ZStack {
                if controller.isBuffering || controller.shownWait != nil {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                        .accessibilityLabel("Getting the video ready")
                } else {
                    Button {
                        presses += 1
                        controller.togglePlayback()
                    } label: {
                        Label(
                            controller.isPlaying ? "Pause" : "Play",
                            systemImage: controller.isPlaying ? "pause.fill" : "play.fill"
                        )
                        .playerMainControl(isLarge: true)
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    .accessibilityIdentifier("playPauseButton")
                    .modifier(SteppingAside(isShown: showsControls))
                }
            }
            .frame(width: Style.playButtonSize, height: Style.playButtonSize)
            skipButton("10 seconds forward", systemImage: "goforward.10", seconds: Self.skipSeconds)
                .keyboardShortcut(.rightArrow, modifiers: [])
                .modifier(SteppingAside(isShown: showsControls))
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func skipButton(_ title: String, systemImage: String, seconds: Double) -> some View {
        Button {
            presses += 1
            controller.skip(by: seconds)
        } label: {
            Label(title, systemImage: systemImage)
                .playerMainControl()
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            if controller.duration > 0 {
                HStack(spacing: Style.spacing) {
                    Text(PlaybackTime.text(shownSeconds))
                        .accessibilityIdentifier("elapsedTime")
                    PlaybackScrubber(controller: controller, scrubSeconds: $scrubSeconds)
                    Text("-" + PlaybackTime.text(controller.duration - shownSeconds))
                        .accessibilityLabel("\(PlaybackTime.text(controller.duration - shownSeconds)) left")
                }
                .font(.footnote.monospacedDigit())
                .environment(\.layoutDirection, .leftToRight)
                .modifier(SteppingAside(isShown: showsControls))
            }
            ViewThatFits(in: .horizontal) {
                options(showsNames: true)
                options(showsNames: false)
            }
            .menuOrder(.fixed)
            .modifier(SteppingAside(isShown: showsControls, hasMenus: true))
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var shownSeconds: Double { scrubSeconds ?? controller.currentPlaybackSeconds }

    /// Names are easier to understand than pictures alone, so they show whenever there's room.
    /// iOS 18 doesn't always find where to press a menu in this row on its own, so each says it.
    private func options(showsNames: Bool) -> some View {
        HStack(spacing: Style.spacing) {
            if !controller.playbackContext.chapters.isEmpty {
                Menu {
                    chapterChoices
                } label: {
                    Label("Chapters", systemImage: "list.bullet")
                        .playerControl(showsName: showsNames)
                }
                .accessibilityActivationPoint(.center)
                .accessibilityIdentifier("chaptersButton")
            }
            if controller.offersSubtitles {
                Menu {
                    SubtitlesMenu(controller: controller, changesSize: !controller.isOnTelevision)
                } label: {
                    Label("Subtitles", systemImage: "captions.bubble")
                        .playerControl(showsName: showsNames)
                }
                .accessibilityActivationPoint(.center)
                .accessibilityIdentifier("subtitlesButton")
            }
            // One language is nothing to choose from.
            if let plan = controller.playbackPlan, plan.audioTracks.count > 1 {
                Menu {
                    AudioChoices(controller: controller)
                } label: {
                    Label("Audio", systemImage: "person.wave.2")
                        .playerControl(showsName: showsNames)
                }
                .accessibilityActivationPoint(.center)
                .accessibilityIdentifier("audioButton")
            }
            PlaybackOptionsMenu(controller: controller, showsName: showsNames)
                .accessibilityActivationPoint(.center)
            // On a TV, neither of these would change anything.
            if picture.canFloat, !controller.isOnTelevision {
                Button {
                    picture.toggleFloatingWindow()
                } label: {
                    Label("Small Window", systemImage: "pip.enter")
                        .playerControl(showsName: showsNames)
                }
                .accessibilityActivationPoint(.center)
                .accessibilityIdentifier("smallWindowButton")
            }
            // An upright screen would cut off most of the picture.
            if isWide, !controller.isOnTelevision {
                Button {
                    presses += 1
                    picture.fillsScreen.toggle()
                } label: {
                    Label(
                        picture.fillsScreen ? "Whole Picture" : "Fill Screen",
                        systemImage: picture.fillsScreen
                            ? "arrow.down.right.and.arrow.up.left"
                            : "arrow.up.left.and.arrow.down.right"
                    )
                    .playerControl(showsName: showsNames)
                }
                .accessibilityActivationPoint(.center)
                .accessibilityIdentifier("fillScreenButton")
            }
        }
    }

    private var chapterChoices: some View {
        let current = controller.playbackContext.chapter(at: controller.currentPlaybackSeconds)
        return ForEach(controller.playbackContext.chapters) { chapter in
            ChoiceButton(
                title: chapter.name,
                detail: PlaybackTime.text(chapter.seconds),
                isSelected: chapter == current
            ) {
                controller.seek(to: chapter.seconds)
            }
            .accessibilityIdentifier("chapter-\(chapter.id)")
        }
    }
}

/// What people say in a downloaded video, looking like the system's own subtitles.
private struct DownloadedSubtitlesView: View {
    let text: String
    let appearance: SubtitleAppearance
    /// The shape of the picture, or zero when it fills the screen.
    let pictureSize: CGSize
    /// Makes room for the timeline below.
    let isRaised: Bool

    var body: some View {
        GeometryReader { geometry in
            let screen = geometry.size
            let height = pictureSize.width > 0
                ? min(screen.height, screen.width * pictureSize.height / pictureSize.width)
                : screen.height
            let edge = (screen.height - height) / 2 + Style.tightSpacing
            Text(text)
                .font(.system(size: fontSize(for: height), weight: .medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, Style.tightSpacing)
                .padding(.vertical, Style.tightSpacing / 2)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: Style.cornerRadius))
                .padding(.horizontal)
                .padding(.bottom, isRaised ? max(edge, Style.playerCenterClearance) : edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .accessibilityIdentifier("downloaded-subtitles")
        }
        .ignoresSafeArea()
    }

    /// Follows the picture, but stays readable when that's small.
    private func fontSize(for height: CGFloat) -> CGFloat {
        let percent = appearance.percentOfPicture ?? 4.5
        return max(height * percent / 100, percent * 3.75)
    }
}

/// Hides a control but keeps its space, so nothing else moves.
private struct SteppingAside: ViewModifier {
    let isShown: Bool
    /// Removing a menu's button would close the menu while someone is still choosing.
    var hasMenus = false

    func body(content: Content) -> some View {
        if hasMenus {
            content
                .opacity(isShown ? 1 : 0)
                .allowsHitTesting(isShown)
                .accessibilityHidden(!isShown)
        } else if isShown {
            content
        } else {
            // Fading alone would leave it listed for VoiceOver and Voice Control.
            content.hidden()
        }
    }
}

/// The timeline: tap or drag to any moment, with marks where chapters begin.
private struct PlaybackScrubber: View {
    let controller: PlaybackController
    @Binding var scrubSeconds: Double?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let position = width * fraction(of: shownSeconds)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.35))
                    .frame(height: Style.tightSpacing)
                Capsule()
                    .fill(Style.accent)
                    .frame(width: position, height: Style.tightSpacing)
                ForEach(controller.playbackContext.chapters.filter { $0.startTicks > 0 }) { chapter in
                    Rectangle()
                        .fill(.white.opacity(0.7))
                        .frame(width: 2, height: Style.spacing)
                        .offset(x: width * fraction(of: chapter.seconds) - 1)
                }
                Circle()
                    .fill(.white)
                    .frame(width: handleSize, height: handleSize)
                    .offset(x: position - handleSize / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard width > 0 else { return }
                        let seconds = controller.duration * min(max(drag.location.x / width, 0), 1)
                        scrubSeconds = seconds
                        Task { await controller.loadPreview(at: seconds) }
                    }
                    .onEnded { _ in
                        if let scrubSeconds {
                            controller.seek(to: scrubSeconds)
                        }
                        scrubSeconds = nil
                    }
            )
            .overlay(alignment: .bottomLeading) {
                if let scrubSeconds {
                    preview(at: scrubSeconds)
                        .offset(
                            x: min(max(position - Style.previewWidth / 2, 0), max(width - Style.previewWidth, 0)),
                            y: -Style.iconButtonSize
                        )
                }
            }
        }
        .frame(height: Style.iconButtonSize)
        .accessibilityRepresentation {
            Slider(
                value: Binding(
                    get: { min(controller.currentPlaybackSeconds, controller.duration) },
                    set: { controller.seek(to: $0) }
                ),
                in: 0...controller.duration,
                step: 10
            ) {
                Text("Playback position")
            }
            .accessibilityValue(
                "\(PlaybackTime.text(controller.currentPlaybackSeconds)) of \(PlaybackTime.text(controller.duration))"
            )
        }
        .accessibilityIdentifier("playbackPosition")
    }

    private var shownSeconds: Double { scrubSeconds ?? controller.currentPlaybackSeconds }

    private var handleSize: CGFloat { scrubSeconds == nil ? Style.spacing : Style.sectionSpacing }

    private func fraction(of seconds: Double) -> Double {
        min(max(seconds / max(controller.duration, 1), 0), 1)
    }

    /// What's at the moment under the finger.
    private func preview(at seconds: Double) -> some View {
        VStack(spacing: Style.tightSpacing) {
            if let image = controller.previewImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Style.previewWidth)
                    .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
            }
            if let chapter = controller.playbackContext.chapter(at: seconds) {
                Text(chapter.name)
                    .lineLimit(1)
            }
            Text(PlaybackTime.text(seconds))
                .font(.headline.monospacedDigit())
        }
        .frame(width: Style.previewWidth)
        // The timeline is much shorter than the picture.
        .fixedSize(horizontal: false, vertical: true)
        .allowsHitTesting(false)
    }
}
#endif
