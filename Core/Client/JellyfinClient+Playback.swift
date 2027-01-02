import Foundation

/// How a title can play, and how far someone got.
extension JellyfinClient {
    /// - Parameters:
    ///   - mediaSourceID: The copy that's already playing, to ask only about that one.
    ///   - preferredCopyID: The copy someone picked. If the library no longer has it, another one plays.
    ///   - languages: What someone picked in the app, which always wins.
    ///   - expectedLanguages: What to start with otherwise. Without these, the library decides.
    ///   - usesServerSubtitlePlaylists: Whether subtitles must work without `SubtitlePlaylist`, such as over
    ///     AirPlay. The server then has to convert more videos.
    ///   - choosesOriginalTracks: Whether the app picks the sound and shows the words of an original file by itself.
    ///     The server then sends more videos as they are. See `PlaybackPlan.needsSoundChoice`.
    ///   - conversion: What to make new even if the original should play, because it didn't.
    public func playbackPlan(
        for item: JellyfinItem,
        startTimeTicks: Int64? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        mediaSourceID: String? = nil,
        preferredCopyID: String? = nil,
        languages: PlaybackLanguages = PlaybackLanguages(),
        expectedLanguages: ExpectedLanguages? = nil,
        maxBitrate: Int = VideoQuality.unlimitedBitrate,
        usesServerSubtitlePlaylists: Bool = false,
        choosesOriginalTracks: Bool = false,
        conversion: PlaybackConversion = .asNeeded
    ) async throws -> PlaybackPlan {
        var requestBody = PlaybackInfoRequest(
            userID: session.userID,
            mediaSourceID: mediaSourceID,
            startTimeTicks: startTimeTicks ?? item.userData?.playbackPositionTicks ?? 0,
            maxStreamingBitrate: maxBitrate,
            maxAudioChannels: 8,
            audioStreamIndex: audioStreamIndex,
            subtitleStreamIndex: subtitleStreamIndex,
            deviceProfile: DeviceProfile(
                usesServerSubtitlePlaylists: usesServerSubtitlePlaylists && (subtitleStreamIndex ?? -1) >= 0,
                showsSubtitlesOfOriginals: choosesOriginalTracks
            )
        )
        if conversion != .asNeeded {
            requestBody.enableDirectPlay = false
            requestBody.allowAudioStreamCopy = false
        }
        if conversion == .everything {
            requestBody.enableDirectStream = false
            requestBody.allowVideoStreamCopy = false
        }
        var response = try await playbackInfo(for: item.id, body: requestBody)
        if response.mediaSources.count > 1,
           let source = response.source(for: item.id, preferredID: preferredCopyID) {
            response.mediaSources = [source]
            requestBody.mediaSourceID = source.id
        }
        if let source = response.mediaSources.first {
            let audioIndex = audioStreamIndex == nil ? source.audioIndex(for: languages, orElse: expectedLanguages) : nil
            let subtitleIndex = subtitleStreamIndex == nil ? source.subtitleIndex(
                for: languages, orElse: expectedLanguages, audioIndex: audioStreamIndex ?? audioIndex
            ) : nil
            if audioIndex != nil || subtitleIndex != nil {
                return try await playbackPlan(
                    for: item,
                    startTimeTicks: startTimeTicks,
                    audioStreamIndex: audioStreamIndex ?? audioIndex,
                    subtitleStreamIndex: subtitleStreamIndex ?? subtitleIndex,
                    mediaSourceID: source.id,
                    maxBitrate: maxBitrate,
                    usesServerSubtitlePlaylists: usesServerSubtitlePlaylists,
                    choosesOriginalTracks: choosesOriginalTracks,
                    conversion: conversion
                )
            }
        }
        if !choosesOriginalTracks, let source = response.mediaSources.first,
           source.supportsDirectPlay == true,
           let audioIndex = source.audioIndexUnavailableInDirectPlay(requested: audioStreamIndex) {
            // The original file always starts with its own default audio, so ask the server to
            // prepare a stream containing the chosen track instead.
            requestBody.mediaSourceID = source.id
            requestBody.audioStreamIndex = audioIndex
            requestBody.enableDirectPlay = false
            response = try await playbackInfo(for: item.id, body: requestBody)
        }
        if usesServerSubtitlePlaylists, subtitleStreamIndex == nil,
           response.mediaSources.first?.streamsSubtitles(requested: nil) == true {
            // The server turned on default subtitles, so ask for a stream that keeps them in time.
            requestBody.deviceProfile = DeviceProfile(usesServerSubtitlePlaylists: true)
            response = try await playbackInfo(for: item.id, body: requestBody)
        }

        for source in response.mediaSources {
            if let plan = playbackPlan(
                for: item, source: source, playSessionID: response.playSessionId, request: requestBody,
                usesServerSubtitlePlaylists: usesServerSubtitlePlaylists
            ) {
                return plan
            }
        }
        throw JellyfinClientError.noCompatiblePlayback
    }

    /// - Returns: `nil` if the server offers no way to play this copy.
    private func playbackPlan(
        for item: JellyfinItem,
        source: MediaSourceInfo,
        playSessionID: String?,
        request: PlaybackInfoRequest,
        usesServerSubtitlePlaylists: Bool
    ) -> PlaybackPlan? {
        var context = PlaybackPlanContext(
            playSessionID: playSessionID,
            startTimeTicks: request.startTimeTicks,
            audioIndex: request.audioStreamIndex,
            subtitleIndex: request.subtitleStreamIndex
        )
        if source.supportsDirectPlay == true,
           let url = directPlayURL(
               itemID: item.id,
               isAudio: item.isSong,
               source: source,
               playSessionID: playSessionID,
               startTimeTicks: request.startTimeTicks
           ) {
            context.needsSoundChoice = source.audioIndexUnavailableInDirectPlay(requested: request.audioStreamIndex) != nil
            return playbackPlan(itemID: item.id, url: url, source: source, playMethod: "DirectPlay", context: context)
        }
        // Prefer the stream the server prepared: the original container may not play on Apple devices.
        let isDirectStream = source.supportsDirectStream == true
        let preparedURL = isDirectStream || source.supportsTranscoding == true
            ? source.transcodingUrl.flatMap(resolvedMediaURL)
            : nil
        let originalURL = isDirectStream && source.isAppleContainer
            ? directPlayURL(
                itemID: item.id,
                isAudio: item.isSong,
                source: source,
                playSessionID: playSessionID,
                startTimeTicks: request.startTimeTicks,
                static: false
            )
            : nil
        guard let url = preparedURL ?? originalURL else { return nil }
        if preparedURL != nil {
            context.subtitles = source.preparedSubtitles(request.subtitleStreamIndex, usesServerSubtitlePlaylists)
            context.isConverted = !request.allowVideoStreamCopy || source.needsVideoConversion
        }
        return playbackPlan(
            itemID: item.id,
            url: url,
            source: source,
            playMethod: isDirectStream ? "DirectStream" : "Transcode",
            context: context
        )
    }

    func playbackInfo(
        for itemID: String,
        body: PlaybackInfoRequest
    ) async throws -> PlaybackInfoResponse {
        let response: PlaybackInfoResponse
        do {
            response = try await mutation(path: "Items/\(itemID)/PlaybackInfo", body: body)
        } catch JellyfinClientError.requestFailed(404) {
            throw JellyfinClientError.titleMissing
        }
        switch response.errorCode {
        case nil:
            return response
        case "NotAllowed":
            throw JellyfinClientError.playbackNotAllowed
        case "RateLimitExceeded":
            throw JellyfinClientError.tooManyVideosPlaying
        default:
            throw JellyfinClientError.noCompatiblePlayback
        }
    }

    /// The tracks as they are now. Adding subtitles changes the numbers of the others.
    public func tracks(of itemID: String) async throws -> MediaTracks {
        let item: MediaStreamsResponse = try await request(path: "Items/\(itemID)", query: ["fields": "MediaStreams"])
        return MediaTracks(
            audio: item.mediaStreams.filter { $0.type == "Audio" }.map(playbackTrack),
            subtitles: item.mediaStreams.filter { $0.type == "Subtitle" }.map(playbackTrack)
        )
    }

    public func playbackContext(for itemID: String) async throws -> PlaybackContext {
        let metadata: PlaybackMetadataResponse = try await request(
            path: "Items/\(itemID)",
            query: ["fields": "Chapters,Trickplay"]
        )
        let segmentResult: MediaSegmentResult? = try? await request(
            path: "MediaSegments/\(itemID)",
            query: [:]
        )
        let chapters = (metadata.chapters ?? []).enumerated().map { index, chapter in
            PlaybackChapter(
                id: index,
                name: chapter.name ?? "Chapter \(index + 1)",
                startTicks: chapter.startPositionTicks
            )
        }
        let segments = (segmentResult?.items ?? []).map {
            PlaybackSegment(
                id: $0.id,
                type: $0.type,
                startTicks: $0.startTicks,
                endTicks: $0.endTicks
            )
        }
        // The server groups these by video file, then by picture width.
        let sizes = metadata.trickplay?[itemID] ?? metadata.trickplay?.min { $0.key < $1.key }?.value
        let trickplay = sizes?
            .compactMap { width, info -> TrickplaySpec? in
                guard let width = Int(width), let info else { return nil }
                return TrickplaySpec(
                    width: width,
                    thumbnailWidth: info.width,
                    thumbnailHeight: info.height,
                    tileWidth: info.tileWidth,
                    tileHeight: info.tileHeight,
                    thumbnailCount: info.thumbnailCount,
                    intervalMilliseconds: info.interval
                )
            }
            .min { abs($0.width - 320) < abs($1.width - 320) }
        return PlaybackContext(
            chapters: chapters,
            segments: segments,
            trickplay: trickplay
        )
    }

    public func trickplayTile(
        itemID: String,
        tileIndex: Int,
        width: Int,
        mediaSourceID: String?
    ) async throws -> Data {
        let request = authenticatedRequest(
            path: "Videos/\(itemID)/Trickplay/\(width)/\(tileIndex).jpg",
            query: mediaSourceID.map { ["mediaSourceId": $0] } ?? [:]
        )
        return try await Self.validatedData(for: request, with: urlSession)
    }

    public func reportPlaybackStarted(_ plan: PlaybackPlan) async throws {
        try await reportPlayback(
            path: "Sessions/Playing",
            plan: plan,
            positionTicks: plan.startTimeTicks,
            isPaused: false
        )
    }

    public func reportPlaybackProgress(
        _ plan: PlaybackPlan,
        positionTicks: Int64,
        isPaused: Bool
    ) async throws {
        try await reportPlayback(
            path: "Sessions/Playing/Progress",
            plan: plan,
            positionTicks: positionTicks,
            isPaused: isPaused
        )
    }

    public func reportPlaybackStopped(
        _ plan: PlaybackPlan,
        positionTicks: Int64,
        failed: Bool = false
    ) async throws {
        var request = authenticatedRequest(path: "Sessions/Playing/Stopped", query: [:])
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(PlaybackStopRequest(
            itemID: plan.itemID,
            mediaSourceID: plan.mediaSourceID,
            playSessionID: plan.playSessionID,
            positionTicks: positionTicks,
            failed: failed
        ))
        try await Self.performRequest(request, with: urlSession)
    }

    /// Asks the server to keep a stream that nobody watches yet. It throws one away after a minute without news.
    public func keepReady(_ plan: PlaybackPlan) async throws {
        guard let session = plan.playSessionID, !plan.isOriginal else { return }
        try await send("POST", path: "Sessions/Playing/Ping", query: ["playSessionId": session])
    }

    /// Lets the server throw away a stream that nobody will watch.
    public func discard(_ plan: PlaybackPlan) async throws {
        guard let session = plan.playSessionID, !plan.isOriginal else { return }
        try await send("DELETE", path: "Videos/ActiveEncodings", query: ["deviceId": ClientIdentity.deviceID, "playSessionId": session])
    }

    private func send(_ method: String, path: String, query: [String: String]) async throws {
        var request = authenticatedRequest(path: path, query: query)
        request.httpMethod = method
        try await Self.performRequest(request, with: urlSession)
    }

    private func reportPlayback(
        path: String,
        plan: PlaybackPlan,
        positionTicks: Int64,
        isPaused: Bool
    ) async throws {
        var request = authenticatedRequest(path: path, query: [:])
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(PlaybackStateInfo(
            itemID: plan.itemID,
            mediaSourceID: plan.mediaSourceID,
            playSessionID: plan.playSessionID,
            playMethod: plan.playMethod,
            positionTicks: positionTicks,
            isPaused: isPaused,
            audioStreamIndex: plan.selectedAudioIndex,
            subtitleStreamIndex: plan.selectedSubtitleIndex
        ))
        try await Self.performRequest(request, with: urlSession)
    }

    func directPlayURL(
        itemID: String,
        isAudio: Bool,
        source: MediaSourceInfo,
        playSessionID: String?,
        startTimeTicks: Int64,
        static isStatic: Bool = true
    ) -> URL? {
        var components = URLComponents(
            url: session.address.appendingPathComponent("\(isAudio ? "Audio" : "Videos")/\(itemID)/stream"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "static", value: String(isStatic)),
            URLQueryItem(name: "mediaSourceId", value: source.id),
            URLQueryItem(name: "playSessionId", value: playSessionID),
            URLQueryItem(name: "deviceId", value: ClientIdentity.deviceID),
            URLQueryItem(name: "startTimeTicks", value: String(startTimeTicks)),
            URLQueryItem(name: "container", value: source.container)
        ].filter { $0.value != nil }
        return components?.url
    }

    private func playbackPlan(
        itemID: String,
        url: URL,
        source: MediaSourceInfo,
        playMethod: String,
        context: PlaybackPlanContext
    ) -> PlaybackPlan {
        let tracks = source.mediaStreams ?? []
        let audioTracks = tracks
            .filter { $0.type == "Audio" }
            .map(playbackTrack)
        let subtitleTracks = tracks
            .filter { $0.type == "Subtitle" }
            .map(playbackTrack)
        return PlaybackPlan(
            itemID: itemID,
            url: url,
            mediaSourceID: source.id,
            playSessionID: context.playSessionID,
            playMethod: playMethod,
            startTimeTicks: context.startTimeTicks,
            audioTracks: audioTracks,
            subtitleTracks: subtitleTracks,
            selectedAudioIndex: context.audioIndex ?? source.defaultAudioStreamIndex,
            selectedSubtitleIndex: context.subtitleIndex ?? source.defaultSubtitleStreamIndex,
            needsSubtitleCorrection: context.subtitles?.needCorrection == true,
            holdsTextSubtitles: context.subtitles?.holdEveryText == true,
            needsSoundChoice: context.needsSoundChoice,
            isConverted: context.isConverted,
            duration: source.runTimeTicks.map(Ticks.seconds)
        )
    }

    func playbackTrack(_ stream: MediaStream) -> PlaybackTrack {
        let language = stream.localizedLanguage ?? stream.language
        let name = stream.title
            ?? language
            ?? stream.displayTitle
            ?? "Track \(stream.index)"
        return PlaybackTrack(
            index: stream.index,
            name: name,
            isDefault: stream.isDefault == true,
            language: stream.language,
            isText: stream.isText == true,
            isExternal: stream.isExternal == true
        )
    }

    func resolvedMediaURL(_ value: String) -> URL? {
        if let absoluteURL = URL(string: value), absoluteURL.scheme != nil {
            return absoluteURL
        }

        var components = URLComponents(url: session.address, resolvingAgainstBaseURL: false)
        guard let relativeComponents = URLComponents(string: value) else { return nil }
        if value.hasPrefix("/") {
            let basePath = session.address.path
            if !basePath.isEmpty, !relativeComponents.path.hasPrefix("\(basePath)/") {
                components?.path = "\(basePath)\(relativeComponents.path)"
            } else {
                components?.path = relativeComponents.path
            }
        } else {
            components?.path += "/\(relativeComponents.path)"
        }
        components?.percentEncodedQuery = relativeComponents.percentEncodedQuery
        components?.fragment = nil
        return components?.url
    }

    private struct PlaybackPlanContext {
        let playSessionID: String?
        let startTimeTicks: Int64
        let audioIndex: Int?
        let subtitleIndex: Int?
        var subtitles: PreparedSubtitles?
        var isConverted = false
        var needsSoundChoice = false
    }
}
