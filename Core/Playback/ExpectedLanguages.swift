import Foundation

/// The languages someone expects to hear and read before they've picked any in the app.
public struct ExpectedLanguages: Equatable, Sendable {
    /// What this device is set to, such as "pt-BR", most important first.
    let device: [SpokenLanguage]
    /// Whether the library already plays the language that's set in this person's account.
    let followsAccountAudio: Bool
    let followsAccountSubtitles: Bool

    public init(device: [String], account: AccountLanguages = AccountLanguages()) {
        self.device = device.compactMap { SpokenLanguage(device: $0) }
        followsAccountAudio = account.hasAudioChoice
        followsAccountSubtitles = account.hasSubtitleChoice
    }

    func understands(_ stream: MediaStream) -> Bool {
        guard let language = SpokenLanguage(stream) else { return false }
        return device.contains { $0.code == language.code }
    }

    /// The track that suits the first of the device's languages that has one.
    func best(of streams: [MediaStream], current: Int?) -> MediaStream? {
        for wanted in device {
            let matches = streams.filter { SpokenLanguage($0)?.code == wanted.code }
            let ranked = matches.map { stream in (stream: stream, rank: rank(of: stream, for: wanted, current: current)) }
            // The first of several equal ones, as in the file.
            if let highest = ranked.map(\.rank).max() {
                return ranked.first { $0.rank == highest }?.stream
            }
        }
        return nil
    }

    private func rank(of stream: MediaStream, for wanted: SpokenLanguage, current: Int?) -> Int {
        let region = SpokenLanguage(stream)?.region
        var rank = region == wanted.region ? 40 : region == nil ? 20 : 0
        if stream.isExtra { rank -= 100 }
        if stream.isForced == true { rank -= 50 }
        // Pictures of words have to be drawn into the video by the server, which takes longer to start.
        if stream.type == "Subtitle", stream.isText != true { rank -= 30 }
        if stream.index == current { rank += 2 }
        if stream.isDefault == true { rank += 1 }
        return rank
    }
}

/// What someone chose in their account, for every app that uses the library.
public struct AccountLanguages: Decodable, Equatable, Sendable {
    let hasAudioChoice: Bool
    let hasSubtitleChoice: Bool

    public init(hasAudioChoice: Bool = false, hasSubtitleChoice: Bool = false) {
        self.hasAudioChoice = hasAudioChoice
        self.hasSubtitleChoice = hasSubtitleChoice
    }

    public init(from decoder: Decoder) throws {
        let user = try decoder.container(keyedBy: UserKeys.self)
        guard user.contains(.configuration), try !user.decodeNil(forKey: .configuration) else {
            self.init()
            return
        }
        let choices = try user.nestedContainer(keyedBy: ChoiceKeys.self, forKey: .configuration)
        let audio = try choices.decodeIfPresent(String.self, forKey: .audio) ?? ""
        let subtitles = try choices.decodeIfPresent(String.self, forKey: .subtitles) ?? ""
        let mode = try choices.decodeIfPresent(String.self, forKey: .subtitleMode) ?? "Default"
        self.init(hasAudioChoice: !audio.isEmpty, hasSubtitleChoice: !subtitles.isEmpty || mode != "Default")
    }

    private enum UserKeys: String, CodingKey {
        case configuration = "Configuration"
    }

    private enum ChoiceKeys: String, CodingKey {
        case audio = "AudioLanguagePreference"
        case subtitles = "SubtitleLanguagePreference"
        case subtitleMode = "SubtitleMode"
    }
}

/// A language, and which of its variants when that makes a difference to the ear or the eye.
struct SpokenLanguage: Equatable, Sendable {
    /// Three letters, the same ones whichever of the usual codes a file uses.
    let code: String
    private(set) var region: String?

    init?(device identifier: String) {
        self.init(tag: identifier)
        let language = Locale.Language(identifier: identifier)
        let full = Locale.Language(identifier: language.maximalIdentifier)
        region = switch code {
        // Most films come in one version for Spain, and one for all of Latin America.
        case "spa": full.region == .spain ? "ES" : "419"
        case "por": full.region == .brazil ? "BR" : "PT"
        case "fra": full.region == .canada ? "CA" : "FR"
        case "zho": full.script == .hanTraditional ? "TW" : "CN"
        default: full.region?.identifier
        }
    }

    init?(_ stream: MediaStream) {
        guard let tag = stream.language else { return nil }
        self.init(tag: tag)
        region = region ?? Self.region(named: stream.title ?? "", code: code)
    }

    private init?(tag: String) {
        // Two codes that film files use, although no standard knows them.
        let tag = ["pob": "pt-BR", "spl": "es-419"][tag.lowercased()] ?? tag
        // Only what the code says itself: `Locale.Language` would guess the rest.
        let language = Locale.Language.Components(identifier: Locale.identifier(.bcp47, from: tag))
        guard let code = language.languageCode?.identifier(.alpha3), !["und", "mul", "zxx"].contains(code) else { return nil }
        self.code = code
        region = language.region?.identifier
        if code == "zho", let script = language.script {
            region = script == .hanTraditional ? "TW" : "CN"
        } else if code == "spa", let found = region, found != "ES" {
            region = "419"
        }
    }

    /// Files often only name the variant in the track's title, such as "Latin American Spanish".
    private static func region(named title: String, code: String) -> String? {
        let names: [(region: String, words: [String])] = switch code {
        case "spa": [("419", ["latin", "419", "mexic", "méxic"]), ("ES", ["castil", "castell", "spain", "españa", "europe"])]
        case "por": [("BR", ["brazil", "brasil"]), ("PT", ["portugal", "europe"])]
        case "fra": [("CA", ["canad", "québ", "queb", "vfq"]), ("FR", ["france", "vff", "europe", "parisian"])]
        case "zho": [("TW", ["traditional", "繁"]), ("CN", ["simplified", "简"])]
        default: []
        }
        let title = title.lowercased()
        return names.first { $0.words.contains { title.contains($0) } }?.region
    }
}

extension MediaStream {
    /// Someone talking about the film, or describing its picture.
    var isExtra: Bool {
        let title = (title ?? "").lowercased()
        return ["comment", "descri"].contains { title.contains($0) }
    }
}

extension MediaSourceInfo {
    private func streams(_ type: String) -> [MediaStream] {
        (mediaStreams ?? []).filter { $0.type == type }
    }

    /// What someone picked comes first, and then what they'd expect.
    func audioIndex(for languages: PlaybackLanguages, orElse expected: ExpectedLanguages?) -> Int? {
        languages.audio == nil ? expected.flatMap { audioIndex(for: $0) } : audioIndex(for: languages)
    }

    func subtitleIndex(for languages: PlaybackLanguages, orElse expected: ExpectedLanguages?, audioIndex: Int?) -> Int? {
        // Whoever picked the sound didn't want subtitles then.
        guard languages.subtitles == nil, languages.audio == nil, let expected else { return subtitleIndex(for: languages) }
        return subtitleIndex(for: expected, audioIndex: audioIndex ?? defaultAudioStreamIndex)
    }

    /// The sound to switch to, unless the library already chose well.
    func audioIndex(for expected: ExpectedLanguages) -> Int? {
        guard !expected.followsAccountAudio,
              let best = expected.best(of: streams("Audio"), current: defaultAudioStreamIndex),
              best.index != defaultAudioStreamIndex else { return nil }
        return best.index
    }

    /// Subtitles for a video that nobody here would understand without them.
    /// - Parameter audioIndex: The sound that's going to play.
    func subtitleIndex(for expected: ExpectedLanguages, audioIndex: Int?) -> Int? {
        let audio = streams("Audio")
        guard !expected.followsAccountSubtitles,
              let playing = audio.first(where: { $0.index == audioIndex }) ?? audio.first,
              SpokenLanguage(playing) != nil, !expected.understands(playing) else { return nil }
        let subtitles = streams("Subtitle")
        let current = subtitles.first { $0.index == defaultSubtitleStreamIndex }
        guard let best = expected.best(of: subtitles, current: current?.index),
              best.isForced != true, best.index != current?.index else { return nil }
        return best.index
    }
}
