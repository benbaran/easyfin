import SwiftUI

struct HomeView: View {
    @Environment(AppState.self) private var appState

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
                        LazyVGrid(columns: columns, spacing: 24) {
                            ForEach(appState.libraries) { item in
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
            .navigationTitle("Your Libraries")
            .navigationDestination(for: JellyfinItem.self) { item in
                if item.isPlayable {
                    ItemDetailView(item: item)
                } else {
                    ItemListView(title: item.name, parentID: item.id)
                }
            }
            .refreshable {
                await appState.loadLibraries()
            }
        }
        .task {
            if appState.libraries.isEmpty {
                await appState.loadLibraries()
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
            items = try await appState.client?.items(parentID: parentID) ?? []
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
