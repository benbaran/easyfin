import CinewispCore
import SwiftUI

/// Play, and everything else someone can do with a title on its page.
struct TitleActions: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
#if os(tvOS)
    @FocusState private var isPlayActionFocused: Bool
#endif
    let model: TitlePageModel
    /// The copy of this title that plays, or `nil` to choose automatically.
    @State private var copyID: String?

    var body: some View {
#if os(tvOS)
        // Close enough for six buttons to fit without wrapping their names.
        HStack(spacing: Style.groupSpacing) {
            playButton
            otherActions
        }
        .focusSection()
#elseif os(macOS)
        // Symbols alone when the window is narrow. Pointing at one shows its name.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Style.spacing) {
                playButton
                otherActions
            }
            .labelStyle(.titleAndIcon)
            .fixedSize()
            HStack(spacing: Style.spacing) {
                playButton
                    .labelStyle(.titleAndIcon)
                otherActions
            }
            .labelStyle(.iconOnly)
        }
#else
        playButton
        if dynamicTypeSize.isAccessibilitySize {
            // Each one is a full-size button that sets its own width.
            VStack(spacing: Style.spacing) { otherActions }
        } else {
            // A narrow window, or larger text, has no room for six names beside each other.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Style.tightSpacing) { otherActions }
                LazyVGrid(
                    columns: Array(repeating: GridItem(spacing: Style.tightSpacing, alignment: .top), count: 3),
                    spacing: Style.spacing
                ) { otherActions }
            }
            .frame(maxWidth: Style.actionWidth)
        }
#endif
    }

    @ViewBuilder
    private var playButton: some View {
        if appState.client != nil, let playableItem = model.playableItem {
            Button {
                appState.nowPlaying.play(playableItem)
            } label: {
                Label(model.playTitle, systemImage: "play.fill")
#if os(tvOS)
                    .font(.headline)
                    .frame(minWidth: Style.heroActionWidth, minHeight: Style.buttonHeight)
#else
                    .actionLabel()
#endif
            }
            .prominentButton()
            .accessibilityLabel(model.spokenPlayTitle)
            .accessibilityIdentifier("playButton")
#if os(tvOS)
            .focused($isPlayActionFocused)
            .defaultFocus($isPlayActionFocused, true)
#endif
        }
    }

    @ViewBuilder
    private var otherActions: some View {
        if model.item.isPlayable, model.item.hasProgress, appState.client != nil {
            Button {
                appState.nowPlaying.play(model.item, fromBeginning: true)
            } label: {
                TitleActionLabel("Start Over", details: "Start from Beginning", systemImage: "arrow.counterclockwise")
            }
            .titleAction()
            .accessibilityIdentifier("startOverButton")
        }
        Group {
            Button {
                Task { await model.togglePlayed(appState: appState) }
            } label: {
                TitleActionLabel(
                    "Watched",
                    details: model.isPlayed ? "Mark Unwatched" : "Mark Watched",
                    systemImage: model.isPlayed ? "checkmark.circle.fill" : "checkmark.circle"
                )
            }
            .titleAction()
            .accessibilityIdentifier("watchedActionButton")

            Button {
                Task { await model.toggleFavorite(appState: appState) }
            } label: {
                TitleActionLabel(
                    "Favorite",
                    details: model.isFavorite ? "Remove Favorite" : "Add to Favorites",
                    systemImage: model.isFavorite ? "heart.fill" : "heart"
                )
            }
            .titleAction()
            .accessibilityIdentifier("favoriteActionButton")

            if model.item.canBeInPlaylist {
                Button {
                    appState.actions.playlistItem = model.item
                } label: {
                    TitleActionLabel("Playlist", details: "Add to Playlist", systemImage: "text.badge.plus")
                }
                .titleAction()
                .accessibilityIdentifier("addToPlaylistButton")
            }
        }
        .disabled(model.isUpdating)
#if !os(tvOS)
        if model.item.isDownloadable {
            downloadAction
        }
#endif
        versionMenu
    }

#if !os(tvOS)
    @ViewBuilder
    private var downloadAction: some View {
        if let download = appState.downloads.download(of: model.item) {
            let progress = download.progress.formatted(.percent.precision(.fractionLength(0)))
            let name = switch download.state {
            case .waiting: "Waiting"
            case .downloading: progress
            case .paused: "Paused"
            case .failed: "Try Again"
            case .finished: "On Device"
            }
            Menu {
                DownloadChoices(download: download) { appState.downloads.remove(download.records) }
            } label: {
                TitleActionLabel(
                    name,
                    details: download.state == .finished ? "Downloaded" : "Download, \(name)",
                    systemImage: download.state == .finished ? "arrow.down.circle.fill" : "arrow.down.circle.dotted"
                )
            }
            .titleAction()
            .accessibilityIdentifier("downloadButton")
        } else {
            Button {
                Task { await appState.downloads.choose(model.item) }
            } label: {
                TitleActionLabel("Download", details: "Download", systemImage: "arrow.down.circle")
            }
            .titleAction()
            .accessibilityIdentifier("downloadButton")
        }
    }
#endif

    /// Only for a title with several copies, so most people never see it.
    @ViewBuilder
    private var versionMenu: some View {
        let choices = VideoCopy.choices(for: model.item)
        if !choices.isEmpty, let userID = appState.client?.session.userID {
            let selection = Binding {
                choices.contains { $0.id == copyID } ? copyID : nil
            } set: {
                copyID = $0
                appState.choices.copies.choose($0, for: model.item.id, userID: userID)
            }
            let details = "Version, \(choices.first { $0.id == copyID }?.title ?? "Automatic")"
            Menu {
                Picker("Version", selection: selection) {
                    Text("Automatic").tag(String?.none)
                    ForEach(choices) { choice in
                        Text(choice.title).tag(Optional(choice.id))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                TitleActionLabel("Version", details: details, systemImage: "square.stack")
            }
            .titleAction()
            // Apple TV doesn't take a menu's name from its label.
            .accessibilityLabel(details)
            .accessibilityIdentifier("versionButton")
            .task(id: model.item.id) {
                copyID = appState.choices.copies.copyID(for: model.item.id, userID: userID)
            }
        }
    }
}

/// A small action under a title's Play button: a symbol with its name below, or side by side where there's room.
private struct TitleActionLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let name: String
    private let details: String
    private let systemImage: String

    /// - Parameter details: What the button does now, for people who hear it instead of seeing its symbol.
    init(_ name: String, details: String, systemImage: String) {
        self.name = name
        self.details = details
        self.systemImage = systemImage
    }

    var body: some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(details)
    }

    @ViewBuilder
    private var content: some View {
#if os(tvOS)
        Label(name, systemImage: systemImage)
            .font(.headline)
            .lineLimit(1)
            .frame(minHeight: Style.buttonHeight)
#elseif os(macOS)
        Label(name, systemImage: systemImage)
            .frame(minHeight: Style.buttonHeight)
            .help(details)
#else
        if dynamicTypeSize.isAccessibilitySize {
            Label(details, systemImage: systemImage)
                .actionLabel()
        } else {
            VStack(spacing: Style.tightSpacing) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .frame(height: 24)
                Text(name)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: Style.iconButtonSize + Style.spacing)
            .contentShape(Rectangle())
        }
#endif
    }
}

private struct TitleActionStyle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
#if !os(iOS)
        content.quietButton()
#else
        if dynamicTypeSize.isAccessibilitySize {
            content.quietButton()
        } else {
            content.buttonStyle(.plain)
        }
#endif
    }
}

private extension View {
    func titleAction() -> some View {
        modifier(TitleActionStyle())
    }
}
