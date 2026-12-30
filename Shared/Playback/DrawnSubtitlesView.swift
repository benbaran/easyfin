import CinewispCore
import SwiftUI

/// The words the app draws over a video, looking like the system's own subtitles. See `DrawnSubtitles`.
struct DrawnSubtitlesView: View {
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
            let edge = max((screen.height - height) / 2 + Style.tightSpacing, Style.subtitleInset)
            Text(text)
                .font(.system(size: fontSize(for: height), weight: .medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, Style.tightSpacing)
                .padding(.vertical, Style.tightSpacing / 2)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: Style.cornerRadius))
                .padding(.horizontal)
                .padding(.bottom, isRaised ? max(edge, Style.playerCenterClearance) : edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .accessibilityIdentifier("drawn-subtitles")
        }
        .ignoresSafeArea()
    }

    /// Follows the picture, but stays readable when that's small.
    private func fontSize(for height: CGFloat) -> CGFloat {
        let percent = appearance.percentOfPicture ?? 4.5
        return max(height * percent / 100, percent * 3.75)
    }
}
