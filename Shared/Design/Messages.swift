import SwiftUI

/// A message in the middle of an otherwise empty screen, with what someone can do about it.
struct MessageView<Actions: View>: View {
    private let title: String
    private let systemImage: String
    private let message: String?
    private let actions: Actions

    init(_ title: String, systemImage: String, message: String? = nil, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title
        self.systemImage = systemImage
        self.message = message
        self.actions = actions()
    }

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message {
                Text(message)
                    .foregroundStyle(Style.detail)
            }
        } actions: {
            VStack(spacing: Style.rowSpacing) {
                actions
            }
            // Buttons below each other are all as wide.
            .frame(idealWidth: Style.messageButtonWidth)
            .padding(.top, Style.tightSpacing)
        }
        .centeredMessage()
    }
}

/// A short note about something that went wrong, without taking over the screen.
struct MessageLabel: View {
    let message: String

    var body: some View {
        Label {
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
        }
        .font(.subheadline)
        .announces(message)
    }
}

/// The app's mark on the screens that introduce it.
struct AppMark: View {
    var body: some View {
        Image(systemName: "play.circle.fill")
            .font(.system(size: Style.logoSize))
            .foregroundStyle(Style.accent)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Reads something out with VoiceOver as soon as it appears or changes, because its focus stays where it was.
    func announces(_ message: String?) -> some View {
        onChange(of: message, initial: true) { _, message in
            guard let message else { return }
            var words = AttributedString(message)
            // Otherwise the button someone just used is read instead.
            words.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(words).post()
        }
    }

    /// Keeps a message in the middle of the screen from becoming one very long line.
    func centeredMessage() -> some View {
        frame(maxWidth: Style.readableWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
