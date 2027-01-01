import CinewispCore
import SwiftUI

/// The title someone is most likely to want next, as one large picture at the top of Home.
struct HomeHeroView: View {
    @Environment(AppState.self) private var appState
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    let item: JellyfinItem
    let identifier: String
    let showDetails: () -> Void
#if os(tvOS)
    let focus: FocusState<String?>.Binding
#endif

    var body: some View {
#if os(tvOS)
        VStack(alignment: .leading, spacing: Style.spacing) {
            words
            HStack(spacing: Style.cardSpacing) {
                Button {
                    appState.nowPlaying.play(item)
                } label: {
                    Label(action, systemImage: "play.fill")
                        .font(.headline)
                        .frame(minWidth: Style.heroActionWidth, minHeight: Style.buttonHeight)
                }
                .prominentButton()
                // Moving the highlight here doesn't read the title above.
                .accessibilityLabel("\(action) \(item.seriesName ?? item.name)")
                .itemMenu(item, isInContinueWatching: item.hasProgress, showDetails: showDetails)
                .accessibilityIdentifier(identifier)
                .focused(focus, equals: identifier)
                Button("Details", action: showDetails)
                    .font(.headline)
                    .quietButton()
                    .accessibilityIdentifier("heroDetailsButton")
                    .focused(focus, equals: "hero-details")
            }
            .padding(.top, Style.groupSpacing)
        }
        .padding(.horizontal, Style.margin)
        .padding(.top, Style.heroTopSpace)
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
        // Otherwise the remote enters at whichever button is closest, which is Details.
        .defaultFocus(focus, identifier, priority: .userInitiated)
#else
        Button {
            appState.nowPlaying.play(item)
        } label: {
            Color.clear
                .heroHeight(horizontalSizeClass == .regular ? 1.4 : 1.25)
                .overlay {
                    AuthenticatedArtworkImage(client: appState.client, item: item, type: "Backdrop", maxWidth: Style.scenePictureWidth)
                }
                .background(Style.artworkBackground)
                .overlay { PictureShade() }
                .clipped()
                .reachesTopOfScreen()
                .continuesBehindSideBar()
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: Style.spacing / 2) {
                        words
                        Label(action, systemImage: "play.fill")
                            .font(.headline)
                            .foregroundStyle(.black)
                            .padding(.horizontal, Style.sectionSpacing)
                            .frame(minHeight: Style.iconButtonSize)
                            .background(.white, in: Capsule())
                            .padding(.top, Style.tightSpacing)
                    }
                    .padding()
                    .padding(.bottom, Style.tightSpacing)
                }
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .itemMenu(item, isInContinueWatching: item.hasProgress, showDetails: showDetails)
        .accessibilityIdentifier(identifier)
#endif
    }

    @ViewBuilder
    private var words: some View {
        TitleLogo(item: item, client: appState.client)
            .foregroundStyle(.white)
        if !details.isEmpty {
            Text(details)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .accessibilityLabel(spokenDetails)
        }
        if item.hasProgress {
            WatchedBar(item: item)
                .frame(maxWidth: Style.wideCardWidth)
        }
    }

    private var action: String { item.hasProgress ? "Resume" : "Play" }

    private var details: String {
        let first = item.type == "Episode" ? item.numberedName : item.productionYear.map(String.init)
        return [first, item.hasProgress ? item.remainingDuration : item.duration]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private var spokenDetails: String {
        let first = item.type == "Episode" ? item.spokenNumberedName : item.productionYear.map(String.init)
        return [first, item.hasProgress ? item.spokenRemainingDuration : item.spokenDuration]
            .compactMap { $0 }
            .joined(separator: ", ")
    }
}
