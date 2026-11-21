import SwiftUI

struct HomeView: View {
    @Environment(AppState.self) private var appState
    @State private var itemToResume: JellyfinItem?

    var body: some View {
        NavigationStack {
            Group {
                if appState.libraries.isEmpty, let error = appState.errorMessage {
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                        Text("Library unavailable")
                            .font(.headline)
                        Text(error)
                            .foregroundStyle(.secondary)
                        Button("Try Again") {
                            Task { await appState.loadLibraries() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                } else if appState.libraries.isEmpty {
                    ProgressView("Loading libraries...")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: homeSectionSpacing) {
                            if !appState.resumeItems.isEmpty {
                                VStack(alignment: .leading, spacing: 16) {
                                    Text("Continue Watching")
                                        .font(.title2.bold())
                                        .padding(.horizontal)
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        LazyHStack(spacing: railSpacing) {
                                            ForEach(appState.resumeItems) { item in
                                                Button {
                                                    itemToResume = item
                                                } label: {
                                                    ResumeItemCard(item: item, client: appState.client)
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityIdentifier("library-\(item.id)")
                                                .accessibilityIdentifier("continue-watching-\(item.id)")
                                            }
                                        }
                                        .padding(.horizontal)
                                    }
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Continue Watching")
                                        .font(.title2.bold())
                                    Text("Start something, and you can pick up here.")
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal)
                            }

                            if !appState.nextUpItems.isEmpty {
                                VStack(alignment: .leading, spacing: 16) {
                                    Text("Next Up")
                                        .font(.title2.bold())
                                        .padding(.horizontal)
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        LazyHStack(spacing: railSpacing) {
                                            ForEach(appState.nextUpItems) { item in
                                                Button {
                                                    itemToResume = item
                                                } label: {
                                                    ResumeItemCard(
                                                        item: item,
                                                        client: appState.client,
                                                        isNextUp: true
                                                    )
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityIdentifier("item-\(item.id)")
                                                .accessibilityIdentifier("next-up-\(item.id)")
                                            }
                                        }
                                        .padding(.horizontal)
                                    }
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Next Up")
                                        .font(.title2.bold())
                                    Text("New episodes will appear here after you watch a series.")
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal)
                            }

                            VStack(alignment: .leading, spacing: 16) {
                                Text("Your Libraries")
                                    .font(.title2.bold())
                                    .padding(.horizontal)
                                LazyVGrid(columns: columns, spacing: 24) {
                                    ForEach(appState.libraries) { item in
                                        NavigationLink(value: item) {
                                            ItemCard(item: item, client: appState.client)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                        .padding(.vertical)
                    }
                }
            }
            .navigationTitle("Home")
            .navigationDestination(for: JellyfinItem.self) { item in
                if item.isPlayable {
                    ItemDetailView(item: item)
                } else {
                    ItemListView(title: item.name, parentID: item.id)
                }
            }
            .refreshable {
                await appState.loadHome()
            }
        }
        .task {
            if appState.libraries.isEmpty || appState.resumeItems.isEmpty || appState.nextUpItems.isEmpty {
                await appState.loadHome()
            }
        }
        .fullScreenCover(item: $itemToResume) { item in
            if let client = appState.client {
                PlayerView(client: client, item: item)
            }
        }
        .onChange(of: itemToResume) { _, newValue in
            if newValue == nil {
                Task { await appState.loadResumeItems() }
                Task { await appState.loadNextUpItems() }
            }
        }
    }

    private var columns: [GridItem] {
#if os(tvOS)
        [GridItem(.adaptive(minimum: 320), spacing: 32)]
#else
        [GridItem(.adaptive(minimum: 150), spacing: 18)]
#endif
    }

    private var railSpacing: CGFloat {
#if os(tvOS)
        36
#else
        16
#endif
    }

    private var homeSectionSpacing: CGFloat {
#if os(tvOS)
        64
#else
        32
#endif
    }
}

private struct ResumeItemCard: View {
    let item: JellyfinItem
    let client: JellyfinClient?
    var isNextUp = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: client?.imageURL(for: item, type: "Backdrop", maxWidth: backdropWidth)) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    LinearGradient(colors: [.purple.opacity(0.45), .black], startPoint: .top, endPoint: .bottom)
                }
                .frame(width: cardWidth, height: cardHeight)
                .clipped()

                LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                    .frame(width: cardWidth, height: cardHeight)

                Image(systemName: "play.circle.fill")
                    .font(.system(size: playIconSize))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white)
                    .padding(playIconPadding)

                if !isNextUp {
                    progressBar
                } else {
                    Text(item.userData?.played == true ? "Watched" : "Next episode")
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.thinMaterial, in: Capsule())
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))

            VStack(alignment: .leading, spacing: 4) {
                if let episodeLabel = item.episodeLabel {
                    Text(episodeLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(item.name)
                    .font(.headline)
                    .lineLimit(2)
                if let remainingDuration = isNextUp ? item.duration : item.remainingDuration {
                    Text(remainingDuration)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: cardWidth, alignment: .leading)
    }

    private var progressBar: some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(.white.opacity(0.28))
                .frame(height: 5)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(.purple)
                        .frame(
                            width: geometry.size.width * progress,
                            height: 5
                        )
                }
        }
        .frame(height: 5)
    }

    private var progress: CGFloat {
        CGFloat(min(max(item.userData?.playedPercentage ?? 0, 0), 100) / 100)
    }

    private var cardWidth: CGFloat {
#if os(tvOS)
        420
#else
        300
#endif
    }

    private var cardHeight: CGFloat {
        cardWidth * 9 / 16
    }

    private var backdropWidth: Int {
        Int(cardWidth * 2)
    }

    private var playIconSize: CGFloat {
#if os(tvOS)
        44
#else
        34
#endif
    }

    private var playIconPadding: CGFloat {
#if os(tvOS)
        24
#else
        14
#endif
    }
}

struct ItemListView: View {
    @Environment(AppState.self) private var appState
    let title: String
    let parentID: String
    @State private var items: [JellyfinItem] = []
    @State private var errorMessage: String?
    @State private var isLoading = true

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else if let errorMessage {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                    Text("Couldn't load items")
                        .font(.headline)
                    Text(errorMessage)
                        .foregroundStyle(.secondary)
                    Button("Try Again") { Task { await load() } }
                }
            } else if items.isEmpty {
                ContentUnavailableView("No items", systemImage: "tray")
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 24) {
                        ForEach(items) { item in
                            NavigationLink(value: item) {
                                ItemCard(item: item, client: appState.client)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
            }
        }
        .navigationTitle(title)
        .task { await load() }
        .navigationDestination(for: JellyfinItem.self) { item in
            if item.isPlayable {
                ItemDetailView(item: item)
            } else {
                ItemListView(title: item.name, parentID: item.id)
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            if AppState.isFixtureMode {
                items = appState.demoLibraryItems()
            } else {
                items = try await appState.client?.items(parentID: parentID) ?? []
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var columns: [GridItem] {
#if os(tvOS)
        [GridItem(.adaptive(minimum: 260), spacing: 28)]
#else
        [GridItem(.adaptive(minimum: 140), spacing: 16)]
#endif
    }
}

struct ItemCard: View {
    let item: JellyfinItem
    let client: JellyfinClient?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            poster
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 5) {
                        if item.userData?.isFavorite == true {
                            Image(systemName: "heart.fill")
                        }
                        if item.userData?.played == true {
                            Image(systemName: "checkmark.circle.fill")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(8)
                }
            Text(item.name)
                .font(.headline)
                .lineLimit(2)
            HStack {
                if let productionYear = item.productionYear {
                    Text(String(productionYear))
                }
                if let duration = item.duration {
                    Text(duration)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var poster: some View {
        AsyncImage(url: client?.imageURL(for: item)) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFit()
            case .empty:
                ZStack {
                    Color.gray.opacity(0.15)
                    ProgressView()
                }
            case .failure:
                placeholder
            @unknown default:
                placeholder
            }
        }
        .aspectRatio(2 / 3, contentMode: .fit)
    }

    private var placeholder: some View {
        ZStack {
            Color.purple.opacity(0.15)
            Image(systemName: "photo")
                .font(.largeTitle)
                .foregroundStyle(.purple)
        }
    }
}
