import SwiftUI

struct LoadingStateView: View {
    let message: String
    @State private var isSlow = false

    init(_ message: String) {
        self.message = message
    }

    var body: some View {
        ProgressView {
            Text(isSlow ? "Still trying. Your library may be waking up…" : message)
                .foregroundStyle(Style.detail)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            try? await Task.sleep(for: .seconds(8))
            isSlow = !Task.isCancelled
        }
    }
}

/// Shown when the account has no libraries, instead of an endless loading spinner.
struct EmptyLibraryView: View {
    let retry: () -> Void

    var body: some View {
        MessageView(
            "Nothing to watch yet",
            systemImage: "film.stack",
            message: "There aren't any movies, shows, or music here yet. Ask the person who set up your library to add some, then try again."
        ) {
            Button(action: retry) {
                Text("Try Again").actionLabel()
            }
            .prominentButton()
            .accessibilityIdentifier("empty-library-retry")
        }
    }
}

/// A small, non-blocking note for when part of Home couldn't load.
struct HomeNoticeView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Style.spacing) {
            Label {
                VStack(alignment: .leading, spacing: Style.tightSpacing) {
                    Text("Some rows couldn't load")
                        .font(.headline)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(Style.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
            Button("Try Again", action: retry)
                .quietButton()
                .accessibilityIdentifier("home-notice-retry")
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: Style.cornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-notice")
    }
}

struct PrimaryErrorView: View {
#if os(iOS)
    @Environment(AppState.self) private var appState
    @State private var isShowingDownloads = false
#endif
    let title: String
    let message: String
    let retry: () -> Void

    var body: some View {
        MessageView(title, systemImage: "exclamationmark.triangle", message: message) {
            Button(action: retry) {
                Text("Try Again").actionLabel()
            }
            .prominentButton()
            .announces("\(title). \(message)")
#if os(iOS)
            // The library can't be reached, but these are here.
            if !appState.downloads.finished.isEmpty {
                Button {
                    isShowingDownloads = true
                } label: {
                    Text("Watch Downloads").actionLabel()
                }
                .quietButton()
                .accessibilityIdentifier("watch-downloads")
            }
#endif
        }
#if os(iOS)
        .navigationDestination(isPresented: $isShowingDownloads) { DownloadsView() }
#endif
    }
}
