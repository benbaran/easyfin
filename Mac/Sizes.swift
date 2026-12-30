import SwiftUI

/// The sizes for the Mac. Every device has the same names, so shared screens fit all of them.
extension Style {
    // A Mac's text is smaller, and a pointer needs less room than a finger.
    static let margin: CGFloat = 20
    static let topSpacing: CGFloat = 16
    static let sectionSpacing: CGFloat = 28
    static let headingSpacing: CGFloat = 10
    static let captionSpacing: CGFloat = 6
    static let labelInset: CGFloat = 10
    static let groupSpacing: CGFloat = 14
    static let cardSpacing: CGFloat = 16
    static let rowSpacing: CGFloat = 10
    static let cornerRadius: CGFloat = 8
    static let wideCardWidth: CGFloat = 220
    static let posterWidth: CGFloat = 140
    static let libraryWidth: CGFloat = 200
    static let thumbnailSize: CGFloat = 36
    static let readableWidth: CGFloat = 420
    static let buttonHeight: CGFloat = 18
    static let iconButtonSize: CGFloat = 28
    static let logoSize: CGFloat = 56
    static let actionWidth: CGFloat = 280
    static let messageButtonWidth: CGFloat = 200
    static let panelPadding: CGFloat = 20
    static let portraitSize: CGFloat = 92
    static let listWidth: CGFloat = 760
    static let queueSpacing: CGFloat = 0
    static let profilePictureSize: CGFloat = 96
    static let albumCoverSize: CGFloat = 200
    static let numberWidth: CGFloat = 24
    static let titleLogoWidth: CGFloat = 340
    static let titleLogoHeight: CGFloat = 110
    static let heroHeight: CGFloat = 380
    static let shortestHero: CGFloat = 260
    static let overviewWidth: CGFloat = 700
    static let playButtonSize: CGFloat = 60
    static let waitWidth: CGFloat = 400
    static let wideWaitWidth: CGFloat = 760
    static let previewWidth: CGFloat = 200
    static let playerCenterClearance: CGFloat = 110
    static let subtitleInset = tightSpacing
    /// A short list or form in a sheet or popover.
    static let popupWidth: CGFloat = 440
    static let popupHeight: CGFloat = 460
    static let shortPopupHeight: CGFloat = 280
    static let volumeWidth: CGFloat = 90

    static let page = Color(nsColor: .windowBackgroundColor)
    static let row = Color(nsColor: .controlBackgroundColor)
}
