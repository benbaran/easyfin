import SwiftUI

/// Counts down to the next episode after one ends, with a clear way to stop it.
struct AutoplayCountdownView: View {
    static let countdownSeconds = 10

    @Environment(\.scenePhase) private var scenePhase
    @State private var secondsLeft = Self.countdownSeconds
    @FocusState private var isPlayNowFocused: Bool
    let episode: JellyfinItem
    let onPlay: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Next episode in \(secondsLeft)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityIdentifier("autoplay-countdown")
                Text(episode.name)
                    .font(.headline)
            }
            HStack(spacing: 12) {
                Button("Play Now", action: onPlay)
                    .buttonStyle(.borderedProminent)
                    .focused($isPlayNowFocused)
                    .accessibilityIdentifier("nextEpisodeButton")
                Button("Cancel", action: onCancel)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("cancelAutoplayButton")
            }
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .onAppear {
            isPlayNowFocused = true
        }
        // Nothing starts on its own while the person is using another app.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            secondsLeft = Self.countdownSeconds
            while secondsLeft > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                secondsLeft -= 1
            }
            onPlay()
        }
    }
}
