import CinewispCore
import SwiftUI

/// The name of a movie or show over its picture, drawn the way it is on its poster when the server has that.
struct TitleLogo: View {
    let item: JellyfinItem
    let client: JellyfinClient?
    @State private var logo: PlatformImage?
    @State private var loadedID: String?

    var body: some View {
        Group {
            if let logo {
                Image(platformImage: logo)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: Style.titleLogoWidth, maxHeight: Style.titleLogoHeight, alignment: .bottomLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    // Dark lettering would otherwise disappear into the picture.
                    .shadow(color: .white.opacity(0.25), radius: 6)
                    .accessibilityLabel(name)
            } else {
                Text(name)
                    .font(.title.bold())
                    .multilineTextAlignment(.leading)
            }
        }
        .accessibilityAddTraits(.isHeader)
        .task(id: item.logoSource?.id) {
            guard loadedID != item.logoSource?.id else { return }
            // A missing logo is fine, because the name is already there.
            let data = try? await client?.logoData(for: item, maxWidth: Style.logoPictureWidth)
            guard !Task.isCancelled else { return }
            logo = if let data { await PlatformImage.prepared(from: data) } else { nil }
            loadedID = item.logoSource?.id
        }
    }

    /// An episode's logo belongs to its show, so its text does too.
    private var name: String {
        item.type == "Episode" ? item.seriesName ?? item.name : item.name
    }
}

/// The dark edge that keeps words readable over a picture.
struct PictureShade: View {
    var body: some View {
        LinearGradient(
            colors: [.clear, .black.opacity(0.9)],
            startPoint: .init(x: 0.5, y: 0.25),
            endPoint: .bottom
        )
        .allowsHitTesting(false)
    }
}

#if os(tvOS)
/// A scene from the highlighted title behind the whole screen.
struct SceneBackground: View {
    let item: JellyfinItem?
    let client: JellyfinClient?
    /// Darker while someone looks through rows of cards.
    var isDimmed = false
    @State private var scene: PlatformImage?
    @State private var shownID: String?

    var body: some View {
        ZStack {
            Style.artworkBackground
            if let scene {
                Image(platformImage: scene)
                    .resizable()
                    .scaledToFill()
                    .id(shownID)
                    .transition(.opacity)
            }
            LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing)
            LinearGradient(
                colors: [.black.opacity(0.35), .clear, .black.opacity(0.85)],
                startPoint: .top,
                endPoint: .bottom
            )
            Color.black.opacity(isDimmed ? 0.55 : 0)
        }
        .animation(.easeInOut(duration: 0.4), value: isDimmed)
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task(id: item?.id) {
            guard let item, item.id != shownID else { return }
            // Moving quickly past several cards shouldn't load each one's picture.
            if shownID != nil {
                try? await Task.sleep(for: .milliseconds(350))
            }
            guard !Task.isCancelled, let image = await picture(of: item), !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.5)) {
                scene = image
                shownID = item.id
            }
        }
    }

    private func picture(of item: JellyfinItem) async -> PlatformImage? {
        if let samples = AppState.samples {
            return samples.picture(for: item, type: "Backdrop")
        }
        let data = try? await client?.artworkData(for: item, type: "Backdrop", maxWidth: Style.scenePictureWidth)
        guard let data else { return nil }
        return await PlatformImage.prepared(from: data)
    }
}
#endif
