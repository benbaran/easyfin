import CinewispCore
import SwiftUI

/// Asks who's watching when the app opens on a device that several people share.
struct ProfileChooserView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var errorMessage: String?
#if os(tvOS)
    @FocusState private var focusedProfileID: String?
#endif

    var body: some View {
        ScrollView {
            VStack(spacing: Style.sectionSpacing * 1.5) {
                Text("Who's watching?")
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if let errorMessage = errorMessage ?? appState.account.errorMessage {
                    MessageLabel(message: errorMessage)
                }
                LazyVGrid(columns: columns, spacing: Style.sectionSpacing) {
                    ForEach(appState.account.savedProfiles) { profile in
                        Button {
                            choose(profile)
                        } label: {
                            ProfileCard(profile: profile)
                        }
                        .cardButton(isRound: true)
                        .accessibilityIdentifier("choose-profile-\(profile.session.userID)")
#if os(tvOS)
                        .focused($focusedProfileID, equals: profile.id)
#endif
                    }
                }
                .frame(maxWidth: gridWidth)
#if os(tvOS)
                .focusSection()
#endif
            }
            .padding()
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height }
        }
        .scrollBounceBehavior(.basedOnSize)
#if os(tvOS)
        .defaultFocus($focusedProfileID, appState.account.savedProfiles.first?.id)
#endif
    }

    private func choose(_ profile: SavedProfile) {
        Task {
            do {
                try await appState.chooseProfile(profile)
            } catch {
                errorMessage = UserFacingError.message(for: error)
            }
        }
    }

    private var pictureSize: CGFloat { Style.profilePictureSize }

    private var columns: [GridItem] {
        let width = Style.cardWidth(pictureSize, isLargeText: dynamicTypeSize.isAccessibilitySize)
        return [GridItem(.adaptive(minimum: width, maximum: width * 1.4), spacing: Style.cardSpacing, alignment: .top)]
    }

    /// Keeps a few profiles together in the middle of a wide screen.
    private var gridWidth: CGFloat {
        let count = CGFloat(min(max(appState.account.savedProfiles.count, 2), 5))
        let width = Style.cardWidth(pictureSize, isLargeText: dynamicTypeSize.isAccessibilitySize)
        return count * (width * 1.3 + Style.cardSpacing)
    }
}

private struct ProfileCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let profile: SavedProfile

    var body: some View {
        VStack(spacing: Style.captionSpacing) {
            ProfilePicture(profile: profile)
                .frame(width: Style.profilePictureSize, height: Style.profilePictureSize)
#if os(tvOS)
                .hoverEffect(.highlight)
#endif
            Text(profile.session.username)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .multilineTextAlignment(.center)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The picture someone chose for their profile, or their first letter.
struct ProfilePicture: View {
    @Environment(AppState.self) private var appState
    let profile: SavedProfile
    @State private var picture: PlatformImage?

    var body: some View {
        Circle()
            .fill(Style.artworkBackground)
            .overlay {
                if let picture = newPicture ?? picture {
                    Image(platformImage: picture)
                        .resizable()
                        .scaledToFill()
                } else {
                    GeometryReader { geometry in
                        Text(profile.session.username.prefix(1).uppercased())
                            .font(.system(size: geometry.size.width * 0.45, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .clipShape(Circle())
            .accessibilityHidden(true)
            .task(id: profile.id) {
                guard AppState.samples == nil else { return }
                let session = profile.session.using(appState.account.address(of: profile))
                picture = (try? await JellyfinClient(session: session).profilePictureData()).flatMap(PlatformImage.init(data:))
            }
    }
    /// Chosen a moment ago, so it shows before the library sends it back.
    private var newPicture: PlatformImage? {
        appState.account.newPictures[profile.id].flatMap(PlatformImage.init(data:))
    }
}
