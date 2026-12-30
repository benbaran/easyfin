import CinewispCore
import SwiftUI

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
                picture = await appState.account.picture(of: profile).flatMap(PlatformImage.init(data:))
            }
    }
    /// Chosen a moment ago, so it shows before the library sends it back.
    private var newPicture: PlatformImage? {
        appState.account.newPictures[profile.id].flatMap(PlatformImage.init(data:))
    }
}
