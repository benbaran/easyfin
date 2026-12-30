#if os(iOS)
import AVKit
import Observation
import SwiftUI

/// The moving picture itself, and where else it can appear: a small floating window or another screen.
@MainActor
@Observable
final class VideoPicture {
    private(set) var canFloat = false
    private(set) var isOnAnotherScreen = false
    /// Fills the screen by cutting off the edges of the picture.
    var fillsScreen = false {
        didSet { view.playerLayer.videoGravity = fillsScreen ? .resizeAspectFill : .resizeAspect }
    }

    /// Whether the viewer can see something, here or elsewhere. Asks the player itself, because `isOnAnotherScreen`
    /// follows a moment later, and a video that seems invisible is converted.
    var isVisible: Bool {
        view.playerLayer.isReadyForDisplay || view.playerLayer.player?.isExternalPlaybackActive == true || floatingWindow?.isPictureInPictureActive == true
    }

    fileprivate let view = PlayerLayerView()
    private var floatingWindow: AVPictureInPictureController?
    private var floatObserver: NSKeyValueObservation?
    private var screenObserver: NSKeyValueObservation?

    func show(_ player: AVPlayer) {
        guard view.playerLayer.player !== player else { return }
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        view.playerLayer.player = player
        screenObserver = player.observe(\.isExternalPlaybackActive, options: [.initial, .new]) { [weak self] player, _ in
            Task { @MainActor in
                // Changes may arrive out of order, so only the current state counts.
                guard let self, self.view.playerLayer.player === player else { return }
                self.isOnAnotherScreen = player.isExternalPlaybackActive
            }
        }
        prepareFloatingWindow()
    }

    func toggleFloatingWindow() {
        guard let floatingWindow else { return }
        if floatingWindow.isPictureInPictureActive {
            floatingWindow.stopPictureInPicture()
        } else {
            floatingWindow.startPictureInPicture()
        }
    }

    private func prepareFloatingWindow() {
        guard floatingWindow == nil, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        floatingWindow = AVPictureInPictureController(playerLayer: view.playerLayer)
        floatingWindow?.canStartPictureInPictureAutomaticallyFromInline = true
        floatObserver = floatingWindow?.observe(
            \.isPictureInPicturePossible,
            options: [.initial, .new]
        ) { [weak self] window, _ in
            let isPossible = window.isPictureInPicturePossible
            Task { @MainActor in
                self?.canFloat = isPossible
            }
        }
    }
}

struct VideoPictureView: UIViewRepresentable {
    let picture: VideoPicture

    func makeUIView(context: Context) -> UIView { picture.view }
    func updateUIView(_ view: UIView, context: Context) {}
}

private final class PlayerLayerView: UIView {
    let playerLayer = AVPlayerLayer()

    init() {
        super.init(frame: .zero)
        layer.addSublayer(playerLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("The video picture is only created in code.")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Otherwise the picture trails behind when the device turns.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
}

/// Apple's own button for playing on a TV or speaker.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.activeTintColor = .white
        view.tintColor = .white
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#endif
