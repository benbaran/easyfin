import Foundation
import Testing
@testable import EasyFinCore

@Test
func normalizesServerAddresses() throws {
    #expect(JellyfinURL.normalizedServerURL(from: " media.local:8096/ ") == URL(string: "http://media.local:8096"))
    #expect(JellyfinURL.normalizedServerURL(from: "https://jellyfin.example/base/") == URL(string: "https://jellyfin.example/base"))
    #expect(JellyfinURL.normalizedServerURL(from: "ftp://jellyfin.example") == nil)
    #expect(JellyfinURL.normalizedServerURL(from: "") == nil)
}

@Test
func identifiesPlayableItems() throws {
    let decoder = JSONDecoder()
    let movie = try decoder.decode(JellyfinItem.self, from: #"{"Id":"1","Name":"Film","Type":"Movie"}"#.data(using: .utf8)!)
    let series = try decoder.decode(JellyfinItem.self, from: #"{"Id":"2","Name":"Show","Type":"Series"}"#.data(using: .utf8)!)

    #expect(movie.isPlayable)
    #expect(!series.isPlayable)
}

@Test
func buildsAuthenticatedMediaURLs() throws {
    let session = JellyfinSession(
        serverURL: try #require(URL(string: "https://jellyfin.example")),
        accessToken: "secret token",
        userID: "user",
        username: "viewer"
    )
    let client = JellyfinClient(session: session)
    let item = JellyfinItem(
        id: "movie",
        name: "Movie",
        type: "Movie",
        overview: nil,
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    let playback = try #require(client.playbackURL(for: item))
    let image = try #require(client.imageURL(for: item))

    #expect(playback.absoluteString.contains("Static=true"))
    #expect(playback.absoluteString.contains("api_key=secret%20token"))
    #expect(image.path == "/Items/movie/Images/Primary")
}
