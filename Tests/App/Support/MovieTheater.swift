@preconcurrency import AVFoundation
@testable import Cinewisp
@testable import CinewispCore
import Foundation
import Testing

/// A library with one movie, or a show, sent in different ways.
@MainActor
final class MovieTheater {
    enum Source {
        /// The first holds two languages and no picture, and the second a picture without sound.
        case original, originalPicture, stream
        /// The library lists two languages, but the player finds none of them in the file.
        case originalWithoutSound
        /// Nothing of it ever arrives.
        case silentStream

        var sendsOriginal: Bool { [.original, .originalPicture, .originalWithoutSound].contains(self) }
        var hasPicture: Bool { self == .originalPicture || self == .originalWithoutSound }
    }

    let controller: PlaybackController
    private let library: StubServer
    private let media: VideoServer
    private let reports: Reports

    var openings: Int { openings(of: "movie") }
    var keptReady: Int { library.requestedPaths.count { $0.hasSuffix("Playing/Ping") } }
    var discarded: Int { library.requestedPaths.count { $0.hasSuffix("ActiveEncodings") } }
    /// Whether the picture and the sound were to stay as they are, each time the movie opened.
    var kept: [[Bool]] { reports.kept }
    var stops: Int { library.requestedPaths.count { $0.hasSuffix("Playing/Stopped") } }
    var wordRequests: Int { library.requestedPaths.count { $0.hasSuffix(".vtt") } }
    var pauseReports: Int { reports.paused }

    func openings(of itemID: String) -> Int {
        library.requestedPaths.count { $0.hasSuffix("\(itemID)/PlaybackInfo") }
    }

    private nonisolated static let subtitles = """
    {"Type":"Subtitle","Index":3,"Language":"eng","IsTextSubtitleStream":true},
    {"Type":"Subtitle","Index":4,"Language":"spa","IsTextSubtitleStream":true},
    {"Type":"Subtitle","Index":5,"Language":"eng","Title":"With sounds","IsTextSubtitleStream":true},
    {"Type":"Subtitle","Index":6,"Language":"fra","IsTextSubtitleStream":false}
    """

    /// What the library was told about a whole title in several parts: that it's watched, or where it goes on.
    var titleMarks: [String] { reports.titleMarks }

    /// - Parameters:
    ///   - isShow: Whether an episode called "next" follows the one that plays.
    ///   - isSplit: Whether the movie is in two files, of which the second is called "next".
    init(
        _ source: Source,
        isShow: Bool = false,
        isSplit: Bool = false,
        languages: PlaybackLanguages = PlaybackLanguages(subtitles: .off),
        hasWords: Bool = true,
        wordsAfter gate: Gate? = nil,
        minute: Duration = .seconds(60),
        settings: (inout PlaybackPreferences) -> Void = { _ in }
    ) async throws {
        let lists = [(3, "eng", "English"), (4, "spa", "Spanish"), (5, "eng", "With sounds")].map { index, language, name in
            """
            #EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="\(name)",DEFAULT=NO,FORCED=NO,AUTOSELECT=YES,\
            URI="words\(index).m3u8",LANGUAGE="\(language)"
            """
        }
        let listOfStreams = """
        #EXTM3U
        \(lists.joined(separator: "\n"))
        #EXT-X-STREAM-INF:BANDWIDTH=100000,CODECS="avc1.42C00A",RESOLUTION=64x64,SUBTITLES="subs"
        main.m3u8

        """
        let video = try await TestVideo.shared.value
        let file = source.hasPicture ? video.file : try await TestVideo.twoLanguages.value
        let media = try await VideoServer(
            video: video,
            pages: Self.words(seconds: video.seconds).merging([
                "/master.m3u8": Data(listOfStreams.utf8), "/Videos/movie/stream": file, "/Videos/next/stream": file
            ]) { $1 },
            trouble: { _ in source == .silentStream ? .silence : .none }
        )
        self.media = media
        let reports = Reports()
        self.reports = reports
        let address = media.address("/master.m3u8")
        let sounds = source == .originalPicture ? "" : """
        {"Type":"Audio","Index":1,"Language":"eng","IsDefault":true},{"Type":"Audio","Index":2,"Language":"fra"},
        """
        let library = StubServer { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix(".vtt") {
                let reply = hasWords ? StubServer.Reply(json: "WEBVTT\n\n00:00.000 --> 00:10.000\nHello") : .init(status: 500)
                return reply.held(by: gate)
            }
            if path.hasSuffix("Playing/Progress") {
                reports.record(request)
            }
            if path.hasSuffix("Episodes") {
                return .init(json: """
                {"Items":[{"Id":"movie","Name":"One","Type":"Episode","SeriesId":"show"},
                {"Id":"next","Name":"Two","Type":"Episode","SeriesId":"show","RunTimeTicks":80000000}],"TotalRecordCount":2}
                """)
            }
            if isSplit, let answer = Self.splitAnswer(request, reports) { return answer }
            guard path.hasSuffix("PlaybackInfo") else { return .init(json: StubServer.items([])) }
            reports.recordOpening(request)
            return .init(json: """
            {"PlaySessionId":"play","MediaSources":[{
              "Id":"source","Container":"mp4","SupportsDirectPlay":\(source.sendsOriginal && Self.takesOriginal(request)),"SupportsTranscoding":true,
              "TranscodingUrl":"\(address)?SegmentContainer=mp4&TranscodeReasons=ContainerNotSupported","DefaultAudioStreamIndex":1,"MediaStreams":[
                \(sounds)
                \(Self.subtitles)
              ]
            }]}
            """)
        }
        self.library = library
        let defaults = MemoryDefaults()
        let preferences = PlaybackPreferencesStore(defaults: defaults)
        preferences.update {
            $0.languages = languages
            settings(&$0)
        }
        controller = PlaybackController(
            client: library.client(for: StubServer.session(user: "ana", address: media.address(""))),
            item: JellyfinItem(
                id: "movie", name: "One", type: isShow ? "Episode" : "Movie", overview: nil, productionYear: nil,
                seriesID: isShow ? "show" : nil,
                runTimeTicks: 80_000_000, imageTags: nil, backdropImageTags: nil, userData: nil, partCount: isSplit ? 2 : nil
            ),
            preferencesStore: preferences,
            copyStore: VideoCopyStore(defaults: defaults),
            minute: minute,
            // The app opens a video again when nothing arrives for a while. On a slow machine, a faster clock would make a
            // healthy one look like that.
            second: source == .silentStream ? .milliseconds(200) : .seconds(1),
            deviceLanguages: [],
            handleFailure: { UserFacingError.message(for: $0) }
        )
        await controller.prepare()
    }

    deinit { media.stop() }

    /// As a real server answers about a title in two files, each of which was watched.
    private nonisolated static func splitAnswer(_ request: URLRequest, _ reports: Reports) -> StubServer.Reply? {
        switch request.url?.path {
        case "/Items/movie":
            return .init(json: #"{"Id":"movie","Name":"One","Type":"Movie","RunTimeTicks":80000000,"PartCount":2}"#)
        case "/Videos/movie/AdditionalParts":
            return .init(json: #"{"Items":[{"Id":"next","Name":"File","Type":"Video","RunTimeTicks":80000000}],"TotalRecordCount":1}"#)
        case "/UserPlayedItems/movie":
            reports.mark("watched")
        case "/UserItems/movie/UserData" where request.httpMethod == "POST":
            reports.mark(request.jsonBody?["Played"] as? Bool == false ? "goes on" : "unclear")
        case "/UserItems/movie/UserData", "/UserItems/next/UserData":
            break
        default:
            return nil
        }
        return .init(json: #"{"PlaybackPositionTicks":0,"Played":true}"#)
    }

    /// A player that can't get one of the listed subtitles gives up on the whole stream.
    private static func words(seconds: Int) -> [String: Data] {
        let list = """
        #EXTM3U
        #EXT-X-TARGETDURATION:\(seconds)
        #EXT-X-VERSION:3
        #EXT-X-PLAYLIST-TYPE:VOD
        #EXTINF:\(seconds).0,
        /words.vtt
        #EXT-X-ENDLIST

        """
        let words = "WEBVTT\nX-TIMESTAMP-MAP=MPEGTS:0,LOCAL:00:00:00.000\n\n00:00.000 --> 00:10.000\nHello\n"
        var pages = ["/words.vtt": Data(words.utf8)]
        for index in 3...5 {
            pages["/words\(index).m3u8"] = Data(list.utf8)
        }
        return pages
    }

    /// As a real server decides: an original has no place for words, unless the app shows them by itself.
    private nonisolated static func takesOriginal(_ request: URLRequest) -> Bool {
        let body = request.jsonBody
        let profile = body?["DeviceProfile"] as? [String: Any]
        let words = profile?["SubtitleProfiles"] as? [[String: String]] ?? []
        let wantsWords = body?["SubtitleStreamIndex"] as? Int ?? -1 >= 0
        return body?["EnableDirectPlay"] as? Bool != false && (!wantsWords || words.contains { $0["Method"] == "External" })
    }

    /// Which of the subtitles the player shows, counted from the first.
    private func shownPosition() async -> Int? {
        guard let item = controller.player?.currentItem,
              let group = try? await item.asset.loadMediaSelectionGroup(for: .legible),
              let option = item.currentMediaSelection.selectedMediaOption(in: group) else { return nil }
        return group.options.firstIndex(of: option)
    }

    /// Whether the player soon says that it shows the right subtitles, or none. Its answer can come a moment late.
    func shows(_ position: Int?) async -> Bool {
        for _ in 0..<1_000 {
            if await shownPosition() == position { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// Whether the player soon has the right language.
    func hears(_ position: Int) async throws -> Bool {
        for _ in 0..<1_000 {
            if try await heardPosition() == position { return true }
            try await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    func heardPosition() async throws -> Int? {
        let item = try #require(controller.player?.currentItem)
        let loaded = try await item.asset.loadMediaSelectionGroup(for: .audible)
        let group = try #require(loaded)
        try #require(group.options.count == 2)
        return item.currentMediaSelection.selectedMediaOption(in: group).flatMap(group.options.firstIndex)
    }
}

/// What the server hears about the video.
private final class Reports: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var openings: [[Bool]] = []
    private var marks: [String] = []

    var titleMarks: [String] { lock.withLock { marks } }

    func mark(_ mark: String) { lock.withLock { marks.append(mark) } }

    var paused: Int { lock.withLock { count } }
    var kept: [[Bool]] { lock.withLock { openings } }

    func recordOpening(_ request: URLRequest) {
        let body = request.jsonBody
        let choices = ["AllowVideoStreamCopy", "AllowAudioStreamCopy"].map { body?[$0] as? Bool != false }
        lock.withLock { openings.append(choices) }
    }

    func record(_ request: URLRequest) {
        guard request.jsonBody?["IsPaused"] as? Bool == true else { return }
        lock.withLock { count += 1 }
    }
}
