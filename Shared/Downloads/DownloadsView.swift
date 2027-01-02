#if !os(tvOS)
import CinewispCore
import SwiftUI

/// Videos saved on this device, in the order they were chosen. A tap plays one, with or without a connection.
struct DownloadsView: View {
    @Environment(AppState.self) private var appState
    @State private var removal: Removal?

    private struct Removal {
        let records: [DownloadRecord]
        let question: String
    }

    var body: some View {
        let downloads = appState.downloads
        PageList(showsTitles: true) {
            if downloads.visible.isEmpty {
#if !os(macOS)
                emptyMessage
                    .listRowBackground(Color.clear)
#endif
            } else {
                Section {
                    ForEach(downloads.visible) { record in
                        DownloadRow(record: record) { remove(record) }
                            .swipeActions {
                                Button("Remove", systemImage: "trash") { remove(record) }
                                    .tint(.red)
                            }
                    }
                }
                Section {
                    LabeledContent("Space Used", value: Self.size(downloads.size(of: downloads.visible)))
                        .accessibilityIdentifier("downloads-space")
                    let watched = downloads.watched
                    if !watched.isEmpty {
                        Button(role: .removalRow) {
                            removal = Removal(
                                records: watched,
                                question: watched.count == 1 ? "Remove 1 watched download?" : "Remove \(watched.count) watched downloads?"
                            )
                        } label: {
                            Text("Remove Watched (\(Self.size(downloads.size(of: watched))))")
                        }
                        .accessibilityIdentifier("remove-watched-downloads")
                    }
                }
            }
#if os(iOS)
            // A Mac has this in its settings window.
            Section {
                Toggle(isOn: Binding(
                    get: { downloads.usesCellular },
                    set: { isOn in Task { await downloads.setUsesCellular(isOn) } }
                )) {
                    Text("Download on Cellular")
                }
                .tint(.green)
                .accessibilityIdentifier("downloads-cellular")
            } footer: {
                Text("When this is off, downloads wait for Wi-Fi. Videos are large and can use a lot of data.")
                    .foregroundStyle(Style.detail)
            }
#endif
        }
        .alignedRows()
#if os(macOS)
        .overlay {
            if downloads.visible.isEmpty { emptyMessage }
        }
#endif
        .screenTitle("Downloads")
        .alert(removal?.question ?? "", isPresented: isPresent($removal), presenting: removal) { removal in
            Button("Remove", role: .destructive) { downloads.remove(removal.records) }
            Button("Cancel", role: .cancel) {}
        } message: { removal in
            Text(removal.records.count == 1
                ? "It stays in your library, and you can download it again."
                : "They stay in your library, and you can download them again.")
        }
        .loadsPage { await downloads.sync() }
    }

    private var emptyMessage: some View {
        MessageView(
            "No downloads yet",
            systemImage: "arrow.down.circle",
            message: "Open a movie or an episode and choose Download. You can then watch it anywhere, even without a connection."
        )
    }

    private func remove(_ record: DownloadRecord) {
        removal = Removal(records: [record], question: "Remove the download of “\(record.item.name)”?")
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

private struct DownloadRow: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let record: DownloadRecord
    let remove: () -> Void

    var body: some View {
        HStack(spacing: Style.rowSpacing) {
            Button(action: open) {
                HStack(spacing: Style.rowSpacing) {
                    if !dynamicTypeSize.isAccessibilitySize {
                        picture
                    }
                    VStack(alignment: .leading, spacing: Style.tightSpacing / 2) {
                        Text(record.item.name)
                            .foregroundStyle(Color.primary)
                            .lineLimit(2)
                        if let episode = record.item.episodeLabel {
                            Text(episode)
                                .accessibilityLabel(record.item.spokenEpisodeLabel ?? episode)
                                .font(.subheadline)
                                .lineLimit(1)
                        }
                        Text(status)
                            .font(.subheadline)
                        if record.state == .downloading || record.state == .paused, let progress = record.progress {
                            ProgressView(value: progress)
                        }
                    }
                    .foregroundStyle(Style.detail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("download-\(record.item.id)")
            control
        }
        .contextMenu {
            if let download = TitleDownload([record]) {
                DownloadChoices(download: download, remove: remove)
            }
        }
    }

    private var picture: some View {
        ZStack {
            Style.artworkBackground
            if let image = PlatformImage(contentsOfFile: appState.downloads.pictureURL(for: record).path) {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: record.item.placeholderSymbol)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(width: Style.thumbnailSize * 2, height: Style.thumbnailSize * 9 / 8)
        .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var control: some View {
        let downloads = appState.downloads
        switch record.state {
        case .downloading, .waiting:
            iconButton("Pause", systemImage: "pause.circle") { downloads.pause(record) }
        case .paused:
            iconButton("Resume Download", systemImage: "arrow.down.circle") { Task { await downloads.resume(record) } }
        case .failed:
            iconButton("Try Again", systemImage: "arrow.clockwise.circle") { Task { await downloads.resume(record) } }
        case .finished:
            EmptyView()
        }
    }

    private func iconButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.title2)
                .frame(width: Style.iconButtonSize, height: Style.iconButtonSize)
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("download-control-\(record.item.id)")
    }

#if os(macOS)
    /// A hotspot looks like Wi-Fi on a Mac.
    private static let waitingForWiFi = "Waiting until this Mac leaves the hotspot"
#else
    private static let waitingForWiFi = "Waiting for Wi-Fi"
#endif

    private var status: String {
        let size = DownloadsView.size(record.state == .finished ? record.receivedBytes : record.expectedBytes ?? 0)
        let percent = (record.progress ?? 0).formatted(.percent.precision(.fractionLength(0)))
        switch record.state {
        case .waiting:
            return appState.downloads.isWaitingForWiFi ? Self.waitingForWiFi : "Waiting"
        case .downloading:
            if appState.downloads.isWaitingForWiFi { return Self.waitingForWiFi }
            return record.expectedBytes == nil ? DownloadsView.size(record.receivedBytes) : "\(percent) of \(size)"
        case .paused:
            return "Paused"
        case .failed:
            return "Didn't finish"
        case .finished:
            return [size, record.item.userData?.played == true ? "Watched" : nil].compactMap { $0 }.joined(separator: " · ")
        }
    }

    private func open() {
        switch record.state {
        case .finished:
            appState.nowPlaying.play(record.item)
        case .paused, .failed:
            Task { await appState.downloads.resume(record) }
        case .waiting, .downloading:
            break
        }
    }
}

/// What someone can do with a title that's here or on its way.
struct DownloadChoices: View {
    @Environment(AppState.self) private var appState
    let download: TitleDownload
    let remove: () -> Void

    var body: some View {
        switch download.state {
        case .waiting, .downloading:
            Button("Pause Download", systemImage: "pause") {
                download.records.filter { [.waiting, .downloading].contains($0.state) }.forEach(appState.downloads.pause)
            }
        case .paused:
            Button("Resume Download", systemImage: "arrow.down", action: goOn)
        case .failed:
            Button("Try Again", systemImage: "arrow.clockwise", action: goOn)
        case .finished:
            EmptyView()
        }
        Button("Remove Download", systemImage: "trash", role: .destructive, action: remove)
    }

    private func goOn() {
        Task {
            for record in download.records where [.paused, .failed].contains(record.state) {
                await appState.downloads.resume(record)
            }
        }
    }
}

/// The download choices in the menu of a title's picture.
struct DownloadMenuItem: View {
    @Environment(AppState.self) private var appState
    let item: JellyfinItem

    var body: some View {
        if let download = appState.downloads.download(of: item) {
            DownloadChoices(download: download) { appState.downloads.remove(download.records) }
        } else if item.isDownloadable {
            Button("Download", systemImage: "arrow.down.circle") {
                Task { await appState.downloads.choose(item) }
            }
        } else if item.type == "Season" {
            Button("Download Season", systemImage: "arrow.down.circle") {
                Task { await appState.downloads.addSeason(item) }
            }
        }
    }
}
#endif
