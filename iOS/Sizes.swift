import SwiftUI

/// The sizes for iPhone and iPad. Every device has the same names, so shared screens fit all of them.
extension Style {
    static let margin: CGFloat = 16
    /// Above the first row. With the space below the buttons there, it's as wide as the margin.
    static let topSpacing: CGFloat = 4
    static let sectionSpacing: CGFloat = 24
    static let headingSpacing: CGFloat = 12
    static let captionSpacing: CGFloat = 6
    static let labelInset: CGFloat = 12
    static let groupSpacing: CGFloat = 16
    static let cardSpacing: CGFloat = 12
    static let rowSpacing: CGFloat = 12
    static let cornerRadius: CGFloat = 10
    static let wideCardWidth: CGFloat = 220
    static let posterWidth: CGFloat = 108
    /// Two fit side by side in the narrowest window on an iPad.
    static let libraryWidth: CGFloat = 136
    static let thumbnailSize: CGFloat = 44
    static let readableWidth: CGFloat = 480
    /// With the padding a button adds, this makes a 44-point target.
    static let buttonHeight: CGFloat = 32
    static let iconButtonSize: CGFloat = 44
    static let logoSize: CGFloat = 56
    static let actionWidth: CGFloat = 448
    static let messageButtonWidth: CGFloat = 240
    static let panelPadding: CGFloat = 16
    static let portraitSize: CGFloat = 92
    /// Rows stretched across an iPad are hard to follow from one side to the other.
    static let listWidth: CGFloat = 700
    /// An iPad has room for larger pictures.
    static let roomyCardScale: CGFloat = 1.25
    static let queueSpacing: CGFloat = 0
    static let profilePictureSize: CGFloat = 112
    static let titleLogoWidth: CGFloat = 280
    static let titleLogoHeight: CGFloat = 96
    static let heroHeight: CGFloat = 300
    /// Enough for the words and the button on the picture.
    static let shortestHero: CGFloat = 260
    static let overviewWidth: CGFloat = 700
    static let playButtonSize: CGFloat = 72
    static let albumCoverSize: CGFloat = 200
    /// Room for two digits, so the names of songs line up.
    static let numberWidth: CGFloat = 24
    /// Short lines are easier to read at a glance.
    static let waitWidth: CGFloat = 400
    static let wideWaitWidth: CGFloat = 760
    static let previewWidth: CGFloat = 176
    /// Lifts a message above the play button.
    static let playerCenterClearance: CGFloat = 140
    static let subtitleInset = tightSpacing

    /// Behind every page, and behind every row or group on one.
    static let page = Color(.systemBackground)
    static let row = Color(.secondarySystemBackground)
}
