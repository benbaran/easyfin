import AVFoundation

/// Hands the player the playlists that `SubtitlePlaylist` corrected.
final class SubtitlePlaylistLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let queue = DispatchQueue(label: "io.github.benbaran.easyfin.subtitle-playlists")
    private let headers: [String: String]

    init(headers: [String: String]) {
        self.headers = headers
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url.flatMap(SubtitlePlaylist.serverURL) else { return false }
        var request = URLRequest(url: url)
        request.allHTTPHeaderFields = headers
        URLSession.shared.dataTask(with: request) { data, response, error in
            Self.queue.async {
                Self.answer(loadingRequest, with: data, response: response, error: error)
            }
        }
        .resume()
        return true
    }

    private static func answer(
        _ loadingRequest: AVAssetResourceLoadingRequest,
        with data: Data?,
        response: URLResponse?,
        error: Error?
    ) {
        guard !loadingRequest.isCancelled else { return }
        guard let data, let response = response as? HTTPURLResponse, let url = response.url,
              response.statusCode == 200 else {
            loadingRequest.finishLoading(with: error ?? URLError(.badServerResponse))
            return
        }
        let playlist = Data(SubtitlePlaylist.corrected(String(bytes: data, encoding: .utf8) ?? "", from: url).utf8)
        loadingRequest.contentInformationRequest?.contentType = "public.m3u-playlist"
        loadingRequest.contentInformationRequest?.contentLength = Int64(playlist.count)
        loadingRequest.dataRequest?.respond(with: playlist)
        loadingRequest.finishLoading()
    }
}
