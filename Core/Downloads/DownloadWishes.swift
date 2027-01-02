import Foundation

/// What someone wants a download to be like.
public struct DownloadWishes: Sendable {
    public var copyID: String?
    public var languages: PlaybackLanguages
    /// What they'd expect to hear if they never picked a language.
    public var expectedLanguages: ExpectedLanguages?
    public var maxBitrate: Int
    /// Whether the library makes new sound, because Apple's player finds none in the original.
    public var makesNewSound: Bool

    public init(
        copyID: String? = nil,
        languages: PlaybackLanguages = PlaybackLanguages(),
        expectedLanguages: ExpectedLanguages? = nil,
        maxBitrate: Int,
        makesNewSound: Bool = false
    ) {
        self.copyID = copyID
        self.languages = languages
        self.expectedLanguages = expectedLanguages
        self.maxBitrate = maxBitrate
        self.makesNewSound = makesNewSound
    }
}

/// A spoken language that a download can have.
public struct DownloadLanguage: Equatable, Hashable, Identifiable, Sendable {
    /// The way the video's file writes it.
    public let code: String
    public let name: String

    public var id: String { code }

    public init(code: String, name: String) {
        self.code = code
        self.name = name
    }

    init?(_ stream: MediaStream) {
        guard let code = stream.language, let language = SpokenLanguage(stream),
              let name = Locale.current.localizedString(forLanguageCode: language.code) else { return nil }
        self.init(code: code, name: name.localizedCapitalized)
    }
}
