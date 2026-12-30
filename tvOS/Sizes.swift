import SwiftUI

/// The sizes for Apple TV. Every device has the same names, so shared screens fit all of them.
extension Style {
    // Apple's guide for Apple TV sets these: 80-point sides, which the system already adds, 40 points between cards,
    // and widths that fit whole cards in a row. A highlighted card grows, so the space around it is wider too.
    static let margin: CGFloat = 0
    /// The part above a page that holds its name and its button.
    static let titleRowHeight: CGFloat = 88
    /// Above the first row of cards, which grow when they're highlighted.
    static let topSpacing: CGFloat = 40
    static let sectionSpacing: CGFloat = 60
    static let headingSpacing: CGFloat = 36
    static let captionSpacing: CGFloat = 20
    /// Moves the name below a highlighted picture out of the way as that grows.
    static let highlightedCaptionShift: CGFloat = 16
    /// Between a name on a picture and the edges, which would otherwise look cramped from the sofa.
    static let labelInset: CGFloat = 24
    /// Between the parts of one group, such as a title's buttons and its description.
    static let groupSpacing: CGFloat = 32
    static let cardSpacing: CGFloat = 40
    /// Between the picture, words, and buttons of a row in a list.
    static let rowSpacing: CGFloat = 24
    static let cornerRadius: CGFloat = 12
    static let wideCardWidth: CGFloat = 410
    static let posterWidth: CGFloat = 260
    static let libraryWidth: CGFloat = 320
    static let thumbnailSize: CGFloat = 80
    static let readableWidth: CGFloat = 760
    static let buttonHeight: CGFloat = 40
    static let iconButtonSize: CGFloat = 66
    static let logoSize: CGFloat = 96
    /// As wide as the fields in a panel.
    static let actionWidth: CGFloat = 696
    static let messageButtonWidth: CGFloat = 400
    static let panelPadding: CGFloat = 32
    static let portraitSize: CGFloat = 217
    static let listWidth: CGFloat = 1_120
    static let queueSpacing: CGFloat = 16
    static let profilePictureSize: CGFloat = 240
    static let albumCoverSize: CGFloat = 240
    static let titleLogoWidth: CGFloat = 640
    static let titleLogoHeight: CGFloat = 200
    static let heroTopSpace: CGFloat = 260
    static let overviewWidth: CGFloat = 1_100
    static let heroActionWidth: CGFloat = 240
    static let scannableSize: CGFloat = 220
    /// Room for the player's own spinner.
    static let playButtonSize: CGFloat = 120
    static let waitWidth: CGFloat = 900
    static let wideWaitWidth: CGFloat = 900
    /// Some TVs cut off the edges of the picture.
    static let subtitleInset: CGFloat = 60
    /// Lifts words above the playback bar.
    static let playerCenterClearance: CGFloat = 300
}
