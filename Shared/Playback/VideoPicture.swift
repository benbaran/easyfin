#if !os(tvOS)
import AVKit
import Observation
import SwiftUI

/// The moving picture itself, and where else it can appear: a small floating window or another screen.
@MainActor
@Observable
final class VideoPicture {
    private(set) var canFloat = false
    /// Fills the screen by cutting off the edges of the picture.
    var fillsScreen = false {
        didSet { view.playerLayer.videoGravity = fillsScreen ? .resizeAspectFill : .resizeAspect }
    }

    /// Whether the viewer can see something, here or elsewhere.
    var isVisible: Bool {
        view.playerLayer.isReadyForDisplay || view.playerLayer.player?.isExternalPlaybackActive == true || floatingWindow?.isPictureInPictureActive == true
    }

    /// Hears whenever the small window opens or closes.
    @ObservationIgnored var onFloat: @MainActor (Bool) -> Void = { _ in }

    fileprivate let view = PlayerLayerView()
    private var floatingWindow: AVPictureInPictureController?
    private var floatObservers: [NSKeyValueObservation] = []

    func show(_ player: AVPlayer) {
        guard view.playerLayer.player !== player else { return }
        player.allowsExternalPlayback = true
#if os(iOS)
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
#endif
        view.playerLayer.player = player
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
#if os(iOS)
        floatingWindow?.canStartPictureInPictureAutomaticallyFromInline = true
#endif
        guard let floatingWindow else { return }
        floatObservers = [
            floatingWindow.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] window, _ in
                let isPossible = window.isPictureInPicturePossible
                Task { @MainActor in self?.canFloat = isPossible }
            },
            floatingWindow.observe(\.isPictureInPictureActive) { [weak self] _, _ in
                // Changes may arrive out of order, so only the current state counts.
                Task { @MainActor in self?.noteFloating() }
            }
        ]
    }

    private func noteFloating() {
        onFloat(floatingWindow?.isPictureInPictureActive == true)
    }
}

#if os(macOS)
struct VideoPictureView: NSViewRepresentable {
    let picture: VideoPicture

    func makeNSView(context: Context) -> NSView { picture.view }
    func updateNSView(_ view: NSView, context: Context) {}
}

private final class PlayerLayerView: NSView {
    let playerLayer = AVPlayerLayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer = playerLayer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("The video picture is only created in code.")
    }
}

/// Apple's own button for playing on a TV or speaker.
struct AirPlayButton: NSViewRepresentable {
    /// A Mac sends one player to a TV, not everything the app plays.
    let player: AVPlayer?

    func makeNSView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.isRoutePickerButtonBordered = false
        view.player = player
        return view
    }

    func updateNSView(_ view: AVRoutePickerView, context: Context) {
        if view.player !== player {
            view.player = player
        }
    }
}
#else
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
#endif
