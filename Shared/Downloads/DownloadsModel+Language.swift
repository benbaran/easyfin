#if !os(tvOS)
import CinewispCore
import Foundation

/// Which spoken language a download should have, if the file can only hold one of several.
struct LanguageQuestion: Equatable {
    let title: JellyfinItem
    let languages: [DownloadLanguage]
}

/// What a download should be like, from this question and from what someone chose before.
extension DownloadsModel {
    /// Downloads one title, after a question if it comes in several languages and only one fits.
    func choose(_ title: JellyfinItem) async {
        guard let userID = account.session?.userID else { return }
        // Without an answer it gets the usual language, and a library that's away is asked again later.
        let languages = try? await account.ask { [weak self] client -> [DownloadLanguage] in
            guard let self else { return [] }
            let wishes = await wishes(for: DownloadRecord(item: title, userID: userID), client: client)
            return try await client.downloadLanguages(for: title, wishes: wishes)
        }
        guard let languages, !languages.isEmpty else { return await add([title]) }
        languageQuestion = LanguageQuestion(title: title, languages: languages)
    }

    func wishes(for record: DownloadRecord, client: JellyfinClient) async -> DownloadWishes {
        let preferences = preferencesStore.load()
        let languages = record.audioLanguage.map { PlaybackLanguages(audio: $0) } ?? preferences.languages
        return DownloadWishes(
            copyID: copyStore.copyID(for: record.item.id, userID: record.userID),
            languages: languages,
            expectedLanguages: languages.audio == nil ? ExpectedLanguages(
                device: Locale.preferredLanguages,
                account: (try? await client.accountLanguages()) ?? AccountLanguages()
            ) : nil,
            maxBitrate: preferences.videoQuality.downloadBitrate,
            makesNewSound: record.makesNewSound == true
        )
    }
}
#endif
