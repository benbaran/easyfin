import CinewispCore
import SwiftUI

struct AuthenticatedArtworkImage: View {
    let client: JellyfinClient?
    let item: JellyfinItem
    let type: String
    let maxWidth: Int
    let contentMode: ArtworkContentMode

    @State private var image: PlatformImage?
    @State private var isUnavailable = false
    @State private var loadedArtworkID: String?

    init(
        client: JellyfinClient?,
        item: JellyfinItem,
        type: String = "Primary",
        maxWidth: Int = 600,
        contentMode: ArtworkContentMode = .fill
    ) {
        self.client = client
        self.item = item
        self.type = type
        self.maxWidth = maxWidth
        self.contentMode = contentMode
    }

    var body: some View {
        Group {
            if let image {
                Image(platformImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode.fills(with: image.size) ? .fill : .fit)
            } else if isUnavailable {
                Image(systemName: item.placeholderSymbol)
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
            } else {
                ProgressView()
            }
        }
        .task(id: artworkID) {
            // Coming back to a screen keeps the picture that's already there.
            guard loadedArtworkID != artworkID else { return }
            image = nil
            isUnavailable = false
            do {
                if let samples = AppState.samples {
                    image = samples.picture(for: item, type: type)
                } else {
                    let data = try await client?.artworkData(for: item, type: type, maxWidth: maxWidth)
                    // Reading a picture takes long enough to interrupt scrolling.
                    image = if let data { await PlatformImage.prepared(from: data) } else { nil }
                }
                isUnavailable = image == nil
                loadedArtworkID = image == nil ? nil : artworkID
            } catch {
                // Leaving the screen isn't a missing picture; it loads again on return.
                isUnavailable = !UserFacingError.isCancellation(error)
            }
        }
    }
}

private extension AuthenticatedArtworkImage {
    var artworkID: String { "\(item.artworkSource.id)-\(type)-\(maxWidth)" }
}

enum ArtworkContentMode {
    case fill
    /// Shows the whole picture in a space of this shape, unless it's so close that only thin bars would be left.
    case fit(CGFloat)

    func fills(with size: CGSize) -> Bool {
        guard case .fit(let shape) = self, size.height > 0 else { return true }
        return abs(size.width / size.height / shape - 1) < 0.15
    }
}
