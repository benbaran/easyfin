import SwiftUI

/// The one place for sizes and colors, so every screen looks the same. Screens shouldn't choose their own.
enum Style {
    static let tightSpacing: CGFloat = 4
    static let spacing: CGFloat = 12

    /// Playlists can hold movies, shows, and music, so their symbol doesn't favor one.
    static let playlistSymbol = "list.and.film"

    /// Black, or white in dark mode, so the color on a screen comes from its pictures.
    static let accent = Color.primary

    /// Words on a button filled with the accent color.
#if os(macOS)
    static let onAccent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .black : .white
    })
#else
    static let onAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .black : .white
    })
#endif

    /// For less important text. The system's secondary color is too faint for small text.
    static let detail = Color.primary.opacity(0.7)

    static let artworkBackground = LinearGradient(
        colors: [Color(white: 0.36), Color(white: 0.12)],
        startPoint: .top,
        endPoint: .bottom
    )

    /// Very large text needs a wider card to stay readable.
    static func cardWidth(_ width: CGFloat, isLargeText: Bool) -> CGFloat {
        isLargeText ? width * 1.5 : width
    }

    /// Wide enough to stay sharp, and the same everywhere, so a picture that's already saved can be used again.
    static let posterPictureWidth = 600
    static let logoPictureWidth = 800
#if os(tvOS)
    static let scenePictureWidth = 1_920
#else
    static let scenePictureWidth = 1_600
#endif

    @MainActor
    static func pictureWidth(for cardWidth: CGFloat) -> Int {
#if os(iOS)
        Int(cardWidth * (UIDevice.current.userInterfaceIdiom == .pad ? roomyCardScale : 1) * 3)
#else
        Int(cardWidth * 3)
#endif
    }
}
