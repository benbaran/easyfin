import Foundation

/// How to save a title on this device.
public struct DownloadPlan: Sendable {
    public let request: URLRequest
    public let mediaSourceID: String?
    /// Exact for an original file, and an estimate for one the server converts while sending it.
    public let expectedBytes: Int64?
    public let subtitles: [DownloadedSubtitles]
    /// How many seconds a converted video should have. An original file has a known size instead.
    public let expectedSeconds: Double?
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
    func downloadPlan(
        for item: JellyfinItem,
        preferredCopyID: String? = nil,
        languages: PlaybackLanguages = PlaybackLanguages(),
        expectedLanguages: ExpectedLanguages? = nil,
        maxBitrate: Int
    ) async throws -> DownloadPlan {
        var body = PlaybackInfoRequest(
            userID: session.userID,
            mediaSourceID: nil,
            startTimeTicks: 0,
            maxStreamingBitrate: maxBitrate,
            maxAudioChannels: 8,
            // Subtitles are saved separately, so the picture doesn't have to be converted to include them.
            subtitleStreamIndex: -1,
            deviceProfile: .downloads
        )
        guard var source = try await playbackInfo(for: item.id, body: body)
            .source(for: item.id, preferredID: preferredCopyID) else {
            throw JellyfinClientError.noCompatiblePlayback
        }
        if source.supportsDirectPlay != true, let audioIndex = source.audioIndex(for: languages, orElse: expectedLanguages) {
            body.mediaSourceID = source.id
            body.audioStreamIndex = audioIndex
            source = try await playbackInfo(for: item.id, body: body).mediaSources.first ?? source
        }
        let isOriginal = source.supportsDirectPlay == true
        let url = isOriginal
            ? directPlayURL(itemID: item.id, isAudio: false, source: source, playSessionID: nil, startTimeTicks: 0)
            : source.transcodingUrl.flatMap(resolvedMediaURL)
        guard let url else { throw JellyfinClientError.noCompatiblePlayback }
        var request = URLRequest(url: url)
        for (name, value) in mediaRequestHeaders {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return DownloadPlan(
            request: request,
            mediaSourceID: source.id,
            expectedBytes: isOriginal || !source.needsVideoConversion ? source.size : Self.convertedSize(of: source, url: url),
            subtitles: (source.mediaStreams ?? [])
                .filter { $0.type == "Subtitle" && $0.isText == true }
                .map { DownloadedSubtitles(track: playbackTrack($0)) },
            expectedSeconds: isOriginal ? nil : source.runTimeTicks.map { Double($0) / 10_000_000 }
        )
    }

    private static func convertedSize(of source: MediaSourceInfo, url: URL) -> Int64? {
        guard let ticks = source.runTimeTicks,
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        let bits = query.filter { ["videobitrate", "audiobitrate"].contains($0.name.lowercased()) }
            .compactMap { $0.value.flatMap(Double.init) }
            .reduce(0, +)
        return bits > 0 ? Int64(bits / 8 * Double(ticks) / 10_000_000) : nil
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
