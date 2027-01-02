import AVKit
import CinewispCore
import SwiftUI

/// Apple's own TV player, with Cinewisp's choices in its playback bar. The remote works as it does in other apps,
/// and everything hides while the video plays.
struct TelevisionPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer
    @Binding private var isPlaybackBarVisible: Bool
    private let controller: PlaybackController
    private let content: Content

    /// What the player shows. Menus are rebuilt only when this changes, so an open one isn't interrupted.
    struct Content: Equatable {
        let item: JellyfinItem
        /// Only for a title that the library keeps in several files.
        let parts: [JellyfinItem]
        let chapters: [PlaybackChapter]
        let audioTracks: [PlaybackTrack]
        let subtitleTracks: [PlaybackTrack]
        let audioIndex: Int?
        let subtitleIndex: Int?
        let subtitleAppearance: SubtitleAppearance
        /// `nil` when these subtitles can't move.
        let subtitleDelay: Double?
        let canFindSubtitles: Bool
        let speed: Float
        let quality: VideoQuality
        let sleepTimer: SleepTimer
        let skipSegment: PlaybackSegment?
        let nextEpisode: JellyfinItem?
        let offersLowerQuality: Bool
    }

    init(player: AVPlayer, controller: PlaybackController, isPlaybackBarVisible: Binding<Bool>) {
        self.player = player
        _isPlaybackBarVisible = isPlaybackBarVisible
        self.controller = controller
        let offersNextEpisode = controller.shouldPromptForNextEpisode && controller.autoplayEpisode == nil
        content = Content(
            item: controller.item,
            parts: controller.parts,
            chapters: controller.playbackContext.chapters,
            audioTracks: controller.playbackPlan?.audioTracks ?? [],
            subtitleTracks: controller.playbackPlan?.subtitleTracks ?? [],
            audioIndex: controller.selectedAudioIndex,
            subtitleIndex: controller.selectedSubtitleIndex,
            subtitleAppearance: controller.subtitleAppearance,
            subtitleDelay: controller.canMoveSubtitles ? controller.subtitleDelay : nil,
            canFindSubtitles: controller.canFindSubtitles,
            speed: controller.playbackSpeed,
            quality: controller.videoQuality,
            sleepTimer: controller.sleepTimer,
            // While the video waits, there's nothing to skip yet.
            skipSegment: controller.shownWait == nil ? controller.activeSkipSegment : nil,
            nextEpisode: offersNextEpisode ? controller.nextEpisode : nil,
            offersLowerQuality: controller.offersLowerQuality
        )
    }

    final class Coordinator: NSObject, AVPlayerViewControllerDelegate {
        var content: Content?
        var player: AVPlayer?
        private let onPlaybackBarChange: (Bool) -> Void
        private let onFloat: (Bool) -> Void

        init(onPlaybackBarChange: @escaping (Bool) -> Void, onFloat: @escaping (Bool) -> Void) {
            self.onPlaybackBarChange = onPlaybackBarChange
            self.onFloat = onFloat
        }

        func playerViewControllerDidStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
            onFloat(true)
        }

        func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
            onFloat(false)
        }

        func playerViewController(
            _ playerViewController: AVPlayerViewController,
            willTransitionToVisibilityOfTransportBar visible: Bool,
            with coordinator: any AVPlayerViewControllerAnimationCoordinator
        ) {
            onPlaybackBarChange(visible)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator { isPlaybackBarVisible = $0 } onFloat: { [weak controller] in controller?.isFloating = $0 }
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let viewController = AVPlayerViewController()
        viewController.delegate = context.coordinator
        viewController.appliesPreferredDisplayCriteriaAutomatically = true
        // Cinewisp's own menus remember these choices and use the server's names for them.
        viewController.speeds = []
        viewController.allowedSubtitleOptionLanguages = []
        return viewController
    }

    func updateUIViewController(_ viewController: AVPlayerViewController, context: Context) {
        let previous = context.coordinator
        let isNewPlayer = previous.player !== player
        guard isNewPlayer || previous.content != content else { return }
        if isNewPlayer {
            player.allowsExternalPlayback = true
            player.usesExternalPlaybackWhileExternalScreenIsActive = true
            viewController.player = player
            controller.hasPicture = { [weak viewController, weak player] in
                viewController?.isReadyForDisplay != false || player?.isExternalPlaybackActive == true
            }
        }
        if isNewPlayer || previous.content?.item != content.item || previous.content?.chapters != content.chapters {
            player.currentItem?.externalMetadata = titleMetadata
            player.currentItem?.navigationMarkerGroups = chapterMarkers
        }
        viewController.transportBarCustomMenuItems = menus
        viewController.contextualActions = prompts
        previous.player = player
        previous.content = content
    }

    // MARK: Title and chapters

    private var titleMetadata: [AVMetadataItem] {
        [
            Self.metadata(.commonIdentifierTitle, content.item.name),
            Self.metadata(.iTunesMetadataTrackSubTitle, content.item.episodeLabel),
            Self.metadata(.commonIdentifierDescription, content.item.overview)
        ].compactMap { $0 }
    }

    private var chapterMarkers: [AVNavigationMarkersGroup] {
        guard !content.chapters.isEmpty else { return [] }
        let markers = content.chapters.map { chapter in
            AVTimedMetadataGroup(
                items: [Self.metadata(.commonIdentifierTitle, chapter.name)].compactMap { $0 },
                timeRange: CMTimeRange(
                    start: CMTime(seconds: chapter.seconds, preferredTimescale: 1_000),
                    duration: .indefinite
                )
            )
        }
        return [AVNavigationMarkersGroup(title: "Chapters", timedNavigationMarkers: markers)]
    }

    private static func metadata(_ identifier: AVMetadataIdentifier, _ value: String?) -> AVMetadataItem? {
        guard let value, !value.isEmpty else { return nil }
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as NSString
        // The player ignores text without a language.
        item.extendedLanguageTag = "und"
        return item
    }

    // MARK: Menus

    /// The playback bar only supports menus one level deep, and some versions leave out any others. Sections are fine.
    private var menus: [UIMenuElement] {
        var menus: [UIMenuElement] = []
        let subtitles = subtitleSections
        if !subtitles.isEmpty {
            menus.append(UIMenu(title: "Subtitles", image: UIImage(systemName: "captions.bubble"), children: subtitles))
        }
        // One language is nothing to choose from.
        if content.audioTracks.count > 1 {
            menus.append(UIMenu(
                title: "Audio",
                image: UIImage(systemName: "person.wave.2"),
                options: .singleSelection,
                children: content.audioTracks.map { track in
                    choice(track.name, isSelected: track.index == content.audioIndex) {
                        Task { await controller.chooseAudio(track) }
                    }
                }
            ))
        }
        if !content.parts.isEmpty {
            menus.append(parts)
        }
        menus += [speeds, qualities, sleepTimers]
        return menus
    }

    private var subtitleSections: [UIMenuElement] {
        var sections: [UIMenuElement] = content.subtitleTracks.isEmpty ? [] : [subtitleChoices, subtitleStyles]
        if let delay = content.subtitleDelay {
            sections.append(UIMenu(
                title: "Subtitle Timing",
                options: [.displayInline, .singleSelection],
                children: SubtitleTiming.choices.map { choice in
                    self.choice(SubtitleTiming.title(choice), isSelected: choice == delay) {
                        Task { await controller.updateSubtitleDelay(choice) }
                    }
                }
            ))
        }
        if content.canFindSubtitles {
            sections.append(UIAction(title: "Find Subtitles…") { _ in controller.isFindingSubtitles = true })
        }
        return sections
    }

    private var subtitleChoices: UIMenu {
        let off = choice("Off", isSelected: (content.subtitleIndex ?? -1) == -1) {
            Task { await controller.chooseSubtitles(nil) }
        }
        let tracks = content.subtitleTracks.map { track in
            choice(track.name, isSelected: track.index == content.subtitleIndex) {
                Task { await controller.chooseSubtitles(track) }
            }
        }
        return UIMenu(options: [.displayInline, .singleSelection], children: [off] + tracks)
    }

    private var subtitleStyles: UIMenu {
        UIMenu(title: "Subtitle Size", options: [.displayInline, .singleSelection], children: SubtitleAppearance.allCases.map { appearance in
            choice(appearance.title, isSelected: appearance == content.subtitleAppearance) {
                controller.updateSubtitleAppearance(appearance)
            }
        })
    }

    private var parts: UIMenu {
        UIMenu(
            title: "Part",
            image: UIImage(systemName: "square.stack"),
            options: .singleSelection,
            children: content.parts.map { part in
                choice("Part \(part.part?.number ?? 1)", isSelected: part.id == content.item.id) {
                    Task { await controller.playPart(part) }
                }
            }
        )
    }

    private var speeds: UIMenu {
        UIMenu(
            title: "Playback Speed",
            image: UIImage(systemName: "speedometer"),
            options: .singleSelection,
            children: PlaybackSpeed.choices.map { speed in
                choice(PlaybackSpeed.title(speed), isSelected: speed == content.speed) {
                    controller.updatePlaybackSpeed(speed)
                }
            }
        )
    }

    private var qualities: UIMenu {
        UIMenu(
            title: "Video Quality",
            image: UIImage(systemName: "sparkles.tv"),
            options: .singleSelection,
            children: VideoQuality.allCases.map { quality in
                choice(quality.title, isSelected: quality == content.quality) {
                    Task { await controller.updateVideoQuality(quality) }
                }
            }
        )
    }

    private var sleepTimers: UIMenu {
        UIMenu(
            title: "Sleep Timer",
            image: UIImage(systemName: "moon.zzz"),
            options: .singleSelection,
            children: SleepTimer.choices.map { timer in
                choice(timer.title(for: content.item), isSelected: timer == content.sleepTimer) {
                    controller.setSleepTimer(timer)
                }
            }
        )
    }

    private func choice(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> UIAction {
        UIAction(title: title, state: isSelected ? .on : .off) { _ in action() }
    }

    /// Next Episode and Skip are independent: either can appear without the other.
    private var prompts: [UIAction] {
        var prompts: [UIAction] = []
        if let segment = content.skipSegment, let title = segment.actionTitle {
            prompts.append(UIAction(title: title) { _ in
                controller.seek(to: Ticks.seconds(segment.endTicks))
            })
        }
        if content.offersLowerQuality {
            prompts.append(UIAction(title: "Lower Quality") { _ in
                Task { await controller.lowerQuality() }
            })
        }
        if content.nextEpisode != nil {
            prompts.append(UIAction(title: "Next Episode") { _ in
                Task { await controller.playNextEpisode() }
            })
        }
        return prompts
    }
}
