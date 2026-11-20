import SwiftUI

struct ItemDetailView: View {
    @Environment(AppState.self) private var appState
    let item: JellyfinItem
    @State private var isShowingPlayer = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ZStack(alignment: .bottomLeading) {
                    AsyncImage(url: appState.client?.imageURL(for: item, type: "Backdrop", maxWidth: 1600)) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        LinearGradient(
                            colors: [.purple.opacity(0.6), .black],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: artworkHeight)
                    .clipped()

                    LinearGradient(
                        colors: [.clear, .black.opacity(0.85)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .frame(height: artworkHeight)

                    Text(item.name)
                        .font(.largeTitle.bold())
                        .foregroundStyle(.white)
                        .padding()
                }

                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        if let productionYear = item.productionYear {
                            Text(String(productionYear))
                        }
                        if let duration = item.duration {
                            Text(duration)
                        }
                    }
                    .foregroundStyle(.secondary)

                    if item.isPlayable, let playbackURL = appState.client?.playbackURL(for: item) {
                        Button {
                            isShowingPlayer = true
                        } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.headline)
                                .frame(maxWidth: 320)
                        }
                        .buttonStyle(.borderedProminent)
                        .fullScreenCover(isPresented: $isShowingPlayer) {
                            PlayerView(url: playbackURL)
                        }
                    }

                    if let overview = item.overview, !overview.isEmpty {
                        Text(overview)
                            .font(.body)
                            .lineSpacing(5)
                    }
                }
                .padding([.horizontal, .bottom])
            }
        }
        .ignoresSafeArea(edges: .top)
    }

    private var artworkHeight: CGFloat {
#if os(tvOS)
        700
#else
        360
#endif
    }
}
