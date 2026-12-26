import AVFoundation

/// Hands the player the playlists that `SubtitlePlaylist` corrected.
final class SubtitlePlaylistLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let queue = DispatchQueue(label: "io.github.benbaran.easyfin.subtitle-playlists")
    private let headers: [String: String]
    private let delay: Double

    /// - Parameter delay: How many seconds later to show the subtitles.
    init(headers: [String: String], delay: Double) {
        self.headers = headers
        self.delay = delay
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url.flatMap(SubtitlePlaylist.serverURL) else { return false }
        var request = URLRequest(url: url)
        request.allHTTPHeaderFields = headers
        URLSession.shared.dataTask(with: request) { [delay] data, response, error in
            Self.queue.async {
                Self.answer(loadingRequest, with: data, response: response, error: error, delay: delay)
            }
        }
        .resume()
        return true
    }

    private static func answer(
        _ loadingRequest: AVAssetResourceLoadingRequest,
        with data: Data?,
        response: URLResponse?,
        error: Error?,
        delay: Double
    ) {
        guard !loadingRequest.isCancelled else { return }
        guard let data, let response = response as? HTTPURLResponse, let url = response.url,
              response.statusCode == 200 else {
            loadingRequest.finishLoading(with: error ?? URLError(.badServerResponse))
            return
        }
        let original = String(bytes: data, encoding: .utf8) ?? ""
        let playlist = Data(SubtitlePlaylist.corrected(original, from: url, delay: delay).utf8)
        loadingRequest.contentInformationRequest?.contentType = "public.m3u-playlist"
        loadingRequest.contentInformationRequest?.contentLength = Int64(playlist.count)
        loadingRequest.dataRequest?.respond(with: playlist)
        loadingRequest.finishLoading()
    }
}
