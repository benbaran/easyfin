import Foundation

/// How to save a title on this device.
public struct DownloadPlan: Sendable {
    /// For the whole file, or for the list of its pieces.
    public let request: URLRequest
    /// A converted video comes in pieces if the library can send them.
    public let pieces: DownloadPieces?
    public let mediaSourceID: String?
    /// Exact for an original file, and an estimate for one the server converts while sending it.
    public let expectedBytes: Int64?
    public let subtitles: [DownloadedSubtitles]
    /// How many seconds a converted video should have. An original file has a known size instead.
    public let expectedSeconds: Double?
    /// Whether it's an original file with sound that Apple's player may not find.
    public let mayBeSilent: Bool
}

extension VideoQuality {
    /// Clear on any iPhone or iPad, for about 5 GB an hour. Larger originals would fill a phone after a few movies.
    static let downloadBitrate = 12_000_000

    public var downloadBitrate: Int {
        switch self {
        case .automatic: Self.downloadBitrate
        case .saveData: Self.dataSavingBitrate
        case .best: Self.unlimitedBitrate
        }
    }
}

public extension JellyfinClient {
    /// Whether this person may save videos on their device.
    func canDownload() async throws -> Bool {
        let user: UserPermissions = try await request(path: "Users/Me", query: [:])
        return user.policy?.allowsDownloads != false
    }

    /// Prefers the original file. The server repackages or converts one that this device couldn't play by itself.
    func downloadPlan(for item: JellyfinItem, wishes: DownloadWishes) async throws -> DownloadPlan {
        let first = try await downloadSource(of: item, wishes: wishes, inPieces: true)
        if first.supportsDirectPlay == true {
            let url = directPlayURL(itemID: item.id, isAudio: false, source: first, playSessionID: nil, startTimeTicks: 0)
            return try downloadPlan(from: first, at: url)
        }
        guard let url = first.transcodingUrl.flatMap(resolvedMediaURL), url.pathExtension.lowercased() == "m3u8" else {
            return try downloadPlan(from: first, at: first.transcodingUrl.flatMap(resolvedMediaURL))
        }
        if let pieces = try await pieces(at: url) {
            return try downloadPlan(from: first, at: url, pieces: pieces)
        }
        // A single file works with every library, but a pause makes it start over.
        let second = try await downloadSource(of: item, wishes: wishes, inPieces: false)
        return try downloadPlan(from: second, at: second.transcodingUrl.flatMap(resolvedMediaURL))
    }

    /// The languages to choose from, beginning with the one a download gets without a choice. Empty when there's nothing
    /// to choose: an original file holds them all, and only a converted one is limited to one.
    func downloadLanguages(for item: JellyfinItem, wishes: DownloadWishes) async throws -> [DownloadLanguage] {
        let source = try await downloadSource(of: item, wishes: wishes, inPieces: true)
        guard source.supportsDirectPlay != true else { return [] }
        let audio = (source.mediaStreams ?? []).filter { $0.type == "Audio" && !$0.isExtra }
        let first = audio.first { $0.index == source.defaultAudioStreamIndex }
        let languages = ([first].compactMap { $0 } + audio).reduce(into: [DownloadLanguage]()) { found, stream in
            guard let language = DownloadLanguage(stream), !found.contains(where: { $0.name == language.name }) else { return }
            found.append(language)
        }
        return languages.count > 1 ? languages : []
    }

    private func downloadSource(of item: JellyfinItem, wishes: DownloadWishes, inPieces: Bool) async throws -> MediaSourceInfo {
        var body = PlaybackInfoRequest(
            userID: session.userID,
            mediaSourceID: nil,
            startTimeTicks: 0,
            maxStreamingBitrate: wishes.maxBitrate,
            maxAudioChannels: 8,
            // Subtitles are saved separately, so the picture doesn't have to be converted to include them.
            subtitleStreamIndex: -1,
            deviceProfile: .downloads(inPieces: inPieces)
        )
        if wishes.makesNewSound {
            body.enableDirectPlay = false
            body.allowAudioStreamCopy = false
        }
        guard let source = try await playbackInfo(for: item.id, body: body)
            .source(for: item.id, preferredID: wishes.copyID) else {
            throw JellyfinClientError.noCompatiblePlayback
        }
        guard source.supportsDirectPlay != true,
              let audioIndex = source.audioIndex(for: wishes.languages, orElse: wishes.expectedLanguages) else { return source }
        body.mediaSourceID = source.id
        body.audioStreamIndex = audioIndex
        return try await playbackInfo(for: item.id, body: body).mediaSources.first ?? source
    }

    private func pieces(at url: URL) async throws -> DownloadPieces? {
        let connection = ConnectionObserver()
        do {
            var pieces = try await streamPieces(at: url, delegate: connection)
            pieces?.needsPace = DownloadPieces.needPace(over: connection.kind)
            return pieces
        } catch JellyfinClientError.requestFailed {
            return nil
        }
    }

    /// The pieces of a stream that the server makes.
    internal func streamPieces(at url: URL, delegate: ConnectionObserver? = nil) async throws -> DownloadPieces? {
        func list(_ url: URL) async throws -> String {
            let data = try await Self.validatedData(for: mediaRequest(url), with: urlSession, delegate: delegate)
            return String(bytes: data, encoding: .utf8) ?? ""
        }
        let recipe = DownloadPieces.recipe(of: url)
        let first = try await list(url)
        if let pieces = DownloadPieces(list: first, at: url, recipe: recipe) { return pieces }
        guard let stream = DownloadPieces.streamAddress(in: first, at: url) else { return nil }
        return DownloadPieces(list: try await list(stream), at: stream, recipe: recipe)
    }

    internal func mediaRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        for (name, value) in mediaRequestHeaders {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }

    private func downloadPlan(from source: MediaSourceInfo, at url: URL?, pieces: DownloadPieces? = nil) throws -> DownloadPlan {
        guard let url else { throw JellyfinClientError.noCompatiblePlayback }
        let isOriginal = source.supportsDirectPlay == true
        return DownloadPlan(
            request: mediaRequest(url),
            pieces: pieces,
            mediaSourceID: source.id,
            expectedBytes: isOriginal || !source.needsVideoConversion ? source.size : Self.convertedSize(of: source, url: url),
            subtitles: (source.mediaStreams ?? [])
                .filter { $0.type == "Subtitle" && $0.isText == true }
                .map { DownloadedSubtitles(track: playbackTrack($0)) },
            expectedSeconds: isOriginal ? nil : source.runTimeTicks.map(Ticks.seconds),
            mayBeSilent: isOriginal && source.mediaStreams?.contains { $0.type == "Audio" } == true
        )
    }

    private static func convertedSize(of source: MediaSourceInfo, url: URL) -> Int64? {
        guard let ticks = source.runTimeTicks,
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        let bits = query.filter { ["videobitrate", "audiobitrate"].contains($0.name.lowercased()) }
            .compactMap { $0.value.flatMap(Double.init) }
            .reduce(0, +)
        return bits > 0 ? Int64(bits / 8 * Ticks.seconds(ticks)) : nil
    }

    /// A subtitle track as a WebVTT file.
    func subtitleData(itemID: String, mediaSourceID: String, index: Int) async throws -> Data {
        try await Self.validatedData(
            for: authenticatedRequest(path: "Videos/\(itemID)/\(mediaSourceID)/Subtitles/\(index)/0/Stream.vtt", query: [:]),
            with: urlSession
        )
    }

    /// Tells the server where someone stopped while it couldn't be reached.
    /// - Returns: `nil` when they've watched it on another device since, whose place is kept.
    @discardableResult
    func send(_ progress: OfflineProgress) async throws -> UserData? {
        let current: LastPlayed = try await request(path: "Items/\(progress.itemID)", query: ["userId": session.userID])
        if let date = current.date, date > progress.date { return nil }
        if progress.isPlayed {
            return try await setPlayed(true, for: progress.itemID)
        }
        return try await mutation(
            path: "UserItems/\(progress.itemID)/UserData",
            query: ["userId": session.userID],
            body: LatePosition(progress)
        )
    }
}

private struct LatePosition: Encodable {
    let positionTicks: Int64
    let lastPlayedDate: String

    init(_ progress: OfflineProgress) {
        positionTicks = progress.positionTicks
        lastPlayedDate = progress.date.formatted(.iso8601)
    }

    enum CodingKeys: String, CodingKey {
        case positionTicks = "PlaybackPositionTicks"
        case lastPlayedDate = "LastPlayedDate"
    }
}

/// When someone last watched a title, on any device.
struct LastPlayed: Decodable {
    let date: Date?

    init(from decoder: Decoder) throws {
        let dates = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(PlayDates.self, forKey: .userData)
        // The server writes more digits after the seconds than the system can read.
        date = dates?.lastPlayedDate.flatMap { try? Date($0.prefix(19) + "Z", strategy: .iso8601) }
    }

    enum CodingKeys: String, CodingKey {
        case userData = "UserData"
    }
}

private struct PlayDates: Decodable {
    let lastPlayedDate: String?

    enum CodingKeys: String, CodingKey {
        case lastPlayedDate = "LastPlayedDate"
    }
}
