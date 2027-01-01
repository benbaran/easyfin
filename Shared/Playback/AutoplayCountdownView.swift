import CinewispCore
import SwiftUI

/// Counts down to the next episode after one ends, with a clear way to stop it.
/// After several episodes without a sign of anyone, it asks and waits instead.
struct AutoplayCountdownView: View {
    /// Long enough to read the choices and reach a remote.
    static let countdownSeconds = 15

    @Environment(\.scenePhase) private var scenePhase
    @State private var secondsLeft = Self.countdownSeconds
    @FocusState private var isPlayNowFocused: Bool
    let episode: JellyfinItem
    var asksFirst = false
    let onPlay: () -> Void
    /// The countdown ended without anyone choosing.
    let onCountdownEnd: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Style.spacing) {
            VStack(alignment: .leading, spacing: Style.tightSpacing) {
                if asksFirst {
                    Text("Are you still watching?")
                        .font(.headline)
                        .accessibilityIdentifier("still-watching")
                    Text("Next: \(episode.name)")
                        .font(.subheadline)
                        .foregroundStyle(Style.detail)
                } else {
                    Text("Next episode in \(secondsLeft)")
                        .font(.subheadline)
                        .foregroundStyle(Style.detail)
                        .monospacedDigit()
                        .accessibilityIdentifier("autoplay-countdown")
                    Text(episode.name)
                        .font(.headline)
                }
            }
            HStack(spacing: Style.spacing) {
                Button(asksFirst ? "Keep Watching" : "Play Now", action: onPlay)
                    .prominentButton()
                    .focused($isPlayNowFocused)
                    .accessibilityIdentifier("nextEpisodeButton")
                Button(asksFirst ? "Not Now" : "Cancel", action: onCancel)
                    .quietButton()
                    .accessibilityIdentifier("cancelAutoplayButton")
            }
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Style.cornerRadius * 1.6))
        .accessibilityElement(children: .contain)
        .announces(
            asksFirst
                ? "Are you still watching?"
                : "\(episode.name) starts in \(SpokenTime.text(seconds: Double(Self.countdownSeconds)))"
        )
        .onAppear {
            isPlayNowFocused = true
        }
        // Nothing starts on its own while the person is using another app.
        .task(id: scenePhase) {
            guard !asksFirst, scenePhase == .active else { return }
            secondsLeft = Self.countdownSeconds
            while secondsLeft > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                secondsLeft -= 1
            }
            onCountdownEnd()
        }
    }
}
