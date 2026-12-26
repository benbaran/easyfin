import SwiftUI

/// Looks for subtitles elsewhere and adds the chosen ones to the video. Closes by itself once they show.
struct FindSubtitlesView: View {
    @Environment(\.dismiss) private var dismiss
    let controller: PlaybackController
    @State private var language: String
    @State private var matches: [SubtitleMatch]?
    @State private var addingID: String?
    @State private var errorMessage: String?
    /// Changes when someone asks to search again.
    @State private var attempt = 0
    @State private var pausedVideo = false

    init(controller: PlaybackController) {
        self.controller = controller
        _language = State(initialValue: controller.preferredSubtitleLanguage ?? Self.deviceLanguages.first ?? "eng")
    }

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    Section {
                        MessageLabel(message: errorMessage)
                        Button("Try Again") { attempt += 1 }
                            .accessibilityIdentifier("retrySubtitleSearch")
                    }
                }
                if languages.count > 1 {
                    Picker("Language", selection: $language) {
                        ForEach(languages, id: \.self) { code in
                            Text(Self.name(of: code)).tag(code)
                        }
                    }
                    .disabled(addingID != nil)
                    .accessibilityIdentifier("subtitleLanguagePicker")
                }
                results
            }
            .alignedRows()
            .screenTitle("Find Subtitles")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("cancelSubtitleSearch")
                }
            }
        }
        .shortSheet()
        .task(id: [language, String(attempt)]) { await search() }
        .onAppear {
            guard controller.isPlaying else { return }
            pausedVideo = true
            controller.togglePlayback()
        }
        .onDisappear {
            // New subtitles reopen the video, which is playing again by now.
            guard pausedVideo, !controller.isPlaying else { return }
            controller.togglePlayback()
        }
    }

    @ViewBuilder
    private var results: some View {
        if let matches {
            if matches.isEmpty {
                ContentUnavailableView(
                    "No subtitles found",
                    systemImage: "captions.bubble",
                    description: Text("Whoever looks after your library may need to turn on subtitle search.")
                )
            } else {
                Section {
                    ForEach(matches) { match in
                        Button {
                            Task { await add(match) }
                        } label: {
                            row(for: match)
                        }
                        .disabled(addingID != nil)
                        .accessibilityIdentifier("subtitle-match-\(match.id)")
                    }
                } footer: {
                    Text("Everyone who uses this library will see the subtitles you add.")
                }
            }
        } else if errorMessage == nil {
            HStack {
                ProgressView()
                Text("Looking for subtitles…")
            }
            .foregroundStyle(Style.detail)
        }
    }

    private func row(for match: SubtitleMatch) -> some View {
        HStack(spacing: Style.spacing) {
            Label {
                VStack(alignment: .leading, spacing: Style.tightSpacing) {
                    Text(title(for: match))
                    Text(match.name)
                        .font(.caption)
                        .foregroundStyle(Style.detail)
                        .lineLimit(1)
                }
            } icon: {
                Image(systemName: match.isExactMatch ? "checkmark.seal" : "captions.bubble")
            }
            Spacer(minLength: 0)
            if addingID == match.id {
                ProgressView()
                    .accessibilityLabel("Adding")
            }
        }
        .contentShape(Rectangle())
    }

    private func title(for match: SubtitleMatch) -> String {
        var parts = [match.isExactMatch ? "Made for this video" : Self.name(of: language)]
        if match.describesSounds {
            parts.append("describes sounds")
        }
        if match.isMachineTranslated {
            parts.append("translated by a computer")
        }
        return parts.joined(separator: ", ")
    }

    private func search() async {
        matches = nil
        errorMessage = nil
        do {
            matches = try await controller.findSubtitles(in: language)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = controller.message(for: error)
        }
    }

    private func add(_ match: SubtitleMatch) async {
        addingID = match.id
        errorMessage = nil
        defer { addingID = nil }
        do {
            try await controller.addSubtitles(match, in: language)
            dismiss()
        } catch {
            errorMessage = controller.message(for: error)
        }
    }

    // MARK: Languages

    private var languages: [String] {
        let preferred = [controller.preferredSubtitleLanguage].compactMap { $0 }
        return (preferred + Self.deviceLanguages).reduce(into: []) { codes, code in
            if !codes.contains(code) { codes.append(code) }
        }
    }

    private static var deviceLanguages: [String] {
        Locale.preferredLanguages.compactMap { Locale(identifier: $0).language.languageCode?.identifier(.alpha3) }
    }

    private static func name(of code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code)?.localizedCapitalized ?? code
    }
}
