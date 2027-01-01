#if !os(tvOS)
import CinewispCore
import SwiftUI

/// The timeline: tap or drag to any moment, with marks where chapters begin.
struct PlaybackScrubber: View {
    let controller: PlaybackController
    @Binding var scrubSeconds: Double?
#if os(macOS)
    /// The moment under the pointer.
    @State private var hoverSeconds: Double?
#endif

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
#if os(macOS)
            .onContinuousHover { phase in
                guard case .active(let location) = phase, width > 0 else {
                    hoverSeconds = nil
                    return
                }
                let seconds = controller.duration * min(max(location.x / width, 0), 1)
                hoverSeconds = seconds
                Task { await controller.loadPreview(at: seconds) }
            }
#endif
            .overlay(alignment: .bottomLeading) {
                if let previewSeconds {
                    let center = width * fraction(of: previewSeconds)
                    preview(at: previewSeconds)
                        .offset(
                            x: min(max(center - Style.previewWidth / 2, 0), max(width - Style.previewWidth, 0)),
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
                "\(SpokenTime.text(seconds: controller.currentPlaybackSeconds)) of \(SpokenTime.text(seconds: controller.duration))"
            )
        }
        .accessibilityIdentifier("playbackPosition")
    }

    /// The moment to show a picture of.
    private var previewSeconds: Double? {
#if os(macOS)
        scrubSeconds ?? hoverSeconds
#else
        scrubSeconds
#endif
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
                Image(platformImage: image)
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
