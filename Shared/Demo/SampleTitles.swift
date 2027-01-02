#if DEBUG
import CinewispCore
import Foundation

/// Everything in the sample library.
extension SampleLibrary {
    static let homeTheater = DiscoveredServer(
        id: "demo-server",
        name: "Home Theater",
        address: {
            guard let url = URL(string: "http://jellyfin.test:8096") else {
                preconditionFailure("The UI test server URL must be valid.")
            }
            return url
        }(),
        version: "12.4.0"
    )

    static let resumeMovie = JellyfinItem(
        id: "demo-movie",
        name: "The Great Adventure",
        type: "Movie",
        overview: "A sample movie for UI verification.",
        productionYear: 2025,
        seriesName: nil,
        parentIndexNumber: nil,
        indexNumber: nil,
        runTimeTicks: 10_800_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 3_600_000_000,
            played: false,
            playedPercentage: 33.3
        )
    )

    static let movieLibrary = JellyfinItem(
        id: "demo-library",
        name: "Movies",
        type: "CollectionFolder",
        overview: nil,
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil,
        collectionType: "movies"
    )

    static let showLibrary = JellyfinItem(
        id: "demo-show-library",
        name: "Shows",
        type: "CollectionFolder",
        overview: nil,
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil,
        collectionType: "tvshows"
    )

    static let musicLibrary = JellyfinItem(
        id: "demo-music-library",
        name: "Music",
        type: "CollectionFolder",
        overview: nil,
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil,
        collectionType: "music"
    )

    static let artist = JellyfinItem(
        id: "demo-artist",
        name: "The Northlights",
        type: "MusicArtist",
        overview: nil,
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    static let album = JellyfinItem(
        id: "demo-album",
        name: "Morning Roads",
        type: "MusicAlbum",
        overview: nil,
        productionYear: 2025,
        artists: ["The Northlights"],
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    /// The words of the first song. Each line takes five seconds.
    static let lyrics = [
        "First light on the morning road", "Every window turns to gold", "", "We don't need to know the way",
        "We have got the whole long day", "", "First light, and the road goes on", "Sing until the night is gone"
    ]

    static let tracks = [
        JellyfinItem(
            id: "demo-song-1", name: "First Light", type: "Audio", overview: nil,
            productionYear: 2025, indexNumber: 1, artists: ["The Northlights"],
            album: "Morning Roads", runTimeTicks: 1_800_000_000,
            imageTags: nil, backdropImageTags: nil, userData: nil
        ),
        JellyfinItem(
            id: "demo-song-2", name: "Open Sky", type: "Audio", overview: nil,
            productionYear: 2025, indexNumber: 2, artists: ["The Northlights"],
            album: "Morning Roads", runTimeTicks: 2_100_000_000,
            imageTags: nil, backdropImageTags: nil, userData: nil
        )
    ]

    static let episode = JellyfinItem(
        id: "demo-episode",
        name: "A New Beginning",
        type: "Episode",
        overview: "The next episode is ready.",
        productionYear: 2025,
        seriesName: "The Great Story",
        parentIndexNumber: 2,
        indexNumber: 4,
        seriesID: "demo-series",
        runTimeTicks: 27_000_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 0,
            played: false,
            playedPercentage: 0
        )
    )

    /// The library keeps this one in two files.
    static let followingEpisode = JellyfinItem(
        id: "demo-episode-2",
        name: "The Road Ahead",
        type: "Episode",
        overview: "The story continues.",
        productionYear: 2025,
        seriesName: "The Great Story",
        parentIndexNumber: 2,
        indexNumber: 5,
        seriesID: "demo-series",
        runTimeTicks: 15_000_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil,
        partCount: 2
    )

    /// The server lists it only as a part of its episode.
    static let followingEpisodePart = JellyfinItem(
        id: "demo-episode-2-part", name: "The Road Ahead", type: "Video", overview: nil, productionYear: nil,
        runTimeTicks: 12_000_000_000, imageTags: nil, backdropImageTags: nil, userData: nil
    )

    static let series = JellyfinItem(
        id: "demo-series",
        name: "The Great Story",
        type: "Series",
        overview: "A sample show for UI verification.",
        productionYear: 2025,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    static let season = JellyfinItem(
        id: "demo-season",
        name: "Season 2",
        type: "Season",
        overview: nil,
        productionYear: 2025,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    static let collection = JellyfinItem(
        id: "demo-collection",
        name: "Family Favorites",
        type: "BoxSet",
        overview: "A demo collection.",
        productionYear: 2025,
        genres: ["Family"],
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 0,
            played: false,
            playedPercentage: 0,
            isFavorite: true
        )
    )

    static let playlist = JellyfinItem(
        id: "demo-playlist",
        name: "Family Night",
        type: "Playlist",
        overview: "A demo playlist of family favorites.",
        productionYear: nil,
        runTimeTicks: nil,
        imageTags: nil,
        backdropImageTags: nil,
        userData: nil
    )

    static let extras = [
        ("trailer", "Trailer", "Trailer"), ("making", "Finding the Way Home", "BehindTheScenes"), ("scene", "The Old Lighthouse", "DeletedScene")
    ].map { id, name, kind in
        JellyfinItem(
            id: "demo-extra-\(id)", name: name, type: kind == "Trailer" ? "Trailer" : "Video", overview: nil, productionYear: nil,
            runTimeTicks: 1_800_000_000, imageTags: nil, backdropImageTags: nil, userData: nil, extraType: kind
        )
    }

    static let movie = JellyfinItem(
        id: "demo-movie",
        name: "The Great Adventure",
        type: "Movie",
        overview: "A warm, sweeping adventure about finding the way home through an unfamiliar world.",
        productionYear: 2025,
        officialRating: "PG",
        communityRating: 8.7,
        genres: ["Adventure", "Family"],
        studios: [
            JellyfinStudio(id: "demo-studio", name: "\(ClientIdentity.applicationName) Studios")
        ],
        people: [
            JellyfinPerson(
                id: "demo-person-1",
                name: "Avery Stone",
                role: "Sam",
                type: "Actor",
                primaryImageTag: nil
            ),
            JellyfinPerson(
                id: "demo-person-2",
                name: "Morgan Lee",
                role: "Director",
                type: "Director",
                primaryImageTag: nil
            )
        ],
        runTimeTicks: 10_800_000_000,
        imageTags: nil,
        backdropImageTags: nil,
        userData: UserData(
            playbackPositionTicks: 3_600_000_000,
            played: false,
            playedPercentage: 33.3,
            isFavorite: true
        ),
        copies: [
            VideoCopy(
                id: "demo-movie", name: "2160p", size: 9_600_000_000, runTimeTicks: 10_800_000_000, width: 3_840, height: 2_160
            ),
            VideoCopy(
                id: "demo-movie-small", name: "720p", size: 900_000_000, runTimeTicks: 10_800_000_000, width: 1_280, height: 720
            )
        ]
    )
}
#endif
