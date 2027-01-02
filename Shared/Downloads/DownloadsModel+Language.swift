#if !os(tvOS)
import CinewispCore
import Foundation

/// Which spoken language a download should have, if the file can only hold one of several.
struct LanguageQuestion: Equatable {
    let title: JellyfinItem
    let languages: [DownloadLanguage]
}

extension DownloadsModel {
    /// Downloads one title, after a question if it comes in several languages and only one fits.
    func choose(_ title: JellyfinItem) async {
        // Without an answer it gets the usual language, and a library that's away is asked again later.
        let languages = try? await account.ask { [weak self] client in
            guard let self else { return [] }
            return try await client.downloadLanguages(for: title, wishes: await wishes(for: title, language: nil, client: client))
        } as [DownloadLanguage]
        guard let languages, !languages.isEmpty else { return await add([title]) }
        languageQuestion = LanguageQuestion(title: title, languages: languages)
    }
}
#endif
