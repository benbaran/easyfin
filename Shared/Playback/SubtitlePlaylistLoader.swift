import AVFoundation
import CinewispCore

/// Hands the player the playlists that `SubtitlePlaylist` corrected.
final class SubtitlePlaylistLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let queue = DispatchQueue(label: "io.github.benbaran.easyfin.subtitle-playlists")
    /// A small server can take more than a minute to convert the first part of a large video.
    private static let secondsForPart = 180.0
    /// The server only shares a conversion between requests that name the same app, so the player must use this too.
    static let userAgent = ClientIdentity.applicationName
    private let headers: [String: String]
    private let delay: Double
    private let resumeSeconds: Double
    /// Which part to ask for before the opening of a video. Only used on the queue, like the tasks.
    private var parts: [URL: URL] = [:]
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    /// - Parameters:
    ///   - delay: How many seconds later to show the subtitles.
    ///   - resumeSeconds: Where a converted video starts, or 0 if that doesn't matter.
    init(headers: [String: String], delay: Double, resumeSeconds: Double = 0) {
        self.headers = headers
        self.delay = delay
        self.resumeSeconds = resumeSeconds
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url.flatMap(SubtitlePlaylist.serverURL) else { return false }
        if let part = parts[url] {
            sendOpening(at: url, after: part, to: loadingRequest)
            return true
        }
        URLSession.shared.dataTask(with: request(for: url)) { [self] data, response, error in
            Self.queue.async {
                self.answer(loadingRequest, with: data, response: response, error: error)
            }
        }
        .resume()
        return true
    }

    /// Takes back what's still being asked, so the server doesn't convert for nobody.
    func stop() {
        Self.queue.async {
            self.tasks.values.forEach { $0.cancel() }
            self.tasks = [:]
        }
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        tasks.removeValue(forKey: ObjectIdentifier(loadingRequest))?.cancel()
    }

    private func request(for url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.allHTTPHeaderFields = headers
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    /// The player gets the opening from the server itself, once the server has it. If the part can't be made,
    /// the player finds out by itself.
    private func sendOpening(at url: URL, after part: URL, to loadingRequest: AVAssetResourceLoadingRequest) {
        var question = request(for: part)
        question.timeoutInterval = Self.secondsForPart
        let identifier = ObjectIdentifier(loadingRequest)
        tasks[identifier] = Task { [question] in
            // The answer starts when the part is ready. The player loads the part itself.
            if let (bytes, _) = try? await URLSession.shared.bytes(for: question) {
                bytes.task.cancel()
            }
            Self.queue.async {
                self.tasks[identifier] = nil
                guard !loadingRequest.isCancelled else { return }
                loadingRequest.redirect = self.request(for: url)
                loadingRequest.response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: nil)
                loadingRequest.finishLoading()
            }
        }
    }

    private func answer(_ loadingRequest: AVAssetResourceLoadingRequest, with data: Data?, response: URLResponse?, error: Error?) {
        guard !loadingRequest.isCancelled else { return }
        guard let data, let response = response as? HTTPURLResponse, let url = response.url,
              response.statusCode == 200 else {
            loadingRequest.finishLoading(with: error ?? URLError(.badServerResponse))
            return
        }
        let original = String(bytes: data, encoding: .utf8) ?? ""
        let resumes = resumeSeconds > 0
        if resumes, let opening = SubtitlePlaylist.opening(of: original, from: url, resumingAt: resumeSeconds) {
            parts[opening.address] = opening.part
        }
        let playlist = Data(SubtitlePlaylist.corrected(original, from: url, delay: delay, holdsOpening: resumes).utf8)
        loadingRequest.contentInformationRequest?.contentType = "public.m3u-playlist"
        loadingRequest.contentInformationRequest?.contentLength = Int64(playlist.count)
        loadingRequest.dataRequest?.respond(with: playlist)
        loadingRequest.finishLoading()
    }
}
