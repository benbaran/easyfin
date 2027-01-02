#if !os(tvOS)
import CinewispCore
import SwiftUI

/// The question before a download that can only have one language, and what kept a download from starting.
private struct DownloadPrompts: ViewModifier {
    @Bindable var downloads: DownloadsModel

    func body(content: Content) -> some View {
        content
            .alert(
                "Choose a Language",
                isPresented: isPresent($downloads.languageQuestion),
                presenting: downloads.languageQuestion
            ) { question in
                ForEach(question.languages) { language in
                    Button(language.name) { Task { await downloads.add([question.title], language: language) } }
                }
                Button("Cancel", role: .cancel) {}
            } message: { question in
                Text("The download of “\(question.title.name)” can only have one spoken language.")
            }
            .alert("That didn't work", isPresented: isPresent($downloads.errorMessage), presenting: downloads.errorMessage) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0) }
    }
}

extension View {
    func downloadPrompts(for downloads: DownloadsModel) -> some View {
        modifier(DownloadPrompts(downloads: downloads))
    }
}
#endif
