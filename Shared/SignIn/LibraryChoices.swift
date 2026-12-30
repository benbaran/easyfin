import CinewispCore
import SwiftUI

/// Offers the library that was found, before showing any other way to connect.
struct FoundLibrary: View {
    let server: DiscoveredServer
    let onConnect: () -> Void
    let onChooseAnother: () -> Void
    @State private var isShowingDetails = false

    var body: some View {
        VStack(spacing: Style.rowSpacing) {
            Text("We found your library")
                .font(.headline)
            Button {
                onConnect()
            } label: {
                Text("Connect to \(server.name)")
                    .actionLabel()
            }
            .prominentButton()
            .accessibilityIdentifier("confirmDiscoveredServerButton")

            Button {
                onChooseAnother()
            } label: {
                Text("Choose Another")
                    .actionLabel()
            }
            .quietButton()
            .accessibilityIdentifier("rejectDiscoveredServerButton")
            Button {
                isShowingDetails = true
            } label: {
                Text("Details")
                    .tapTarget()
            }
            .textButton()
            .accessibilityIdentifier("showServerDetailsButton")
        }
        .multilineTextAlignment(.center)
        .panel()
        .alert("Connection details", isPresented: $isShowingDetails) {
            Button("Done", role: .cancel) {}
        } message: {
            Text(server.address.absoluteString)
        }
    }
}

/// Every library that was found or used before, and a way to look again.
struct LibraryChoices: View {
    @Environment(AppState.self) private var appState
    let onSelect: (DiscoveredServer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Style.rowSpacing) {
            HStack {
                Text("Your libraries")
                    .font(.headline)
                Spacer()
                if appState.servers.isSearching {
                    ProgressView()
                }
            }

            if serverChoices.isEmpty {
                Text("Look for a library on this Wi-Fi network, or type its address below.")
                    .foregroundStyle(Style.detail)
            } else {
                ForEach(serverChoices) { candidate in
                    Button {
                        onSelect(candidate)
                    } label: {
                        HStack {
                            Text(candidate.name)
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .foregroundStyle(Style.detail)
                        }
                        .frame(minHeight: Style.buttonHeight)
                    }
                    .quietButton()
                    .accessibilityIdentifier("server-\(candidate.id)")
                }
            }

            if serverChoices.isEmpty {
                findLibraryButton
                    .prominentButton()
            } else {
                findLibraryButton
                    .quietButton()
            }
        }
        .panel()
    }

    private var findLibraryButton: some View {
        Button {
            Task { await appState.searchForServers() }
        } label: {
            Label(
                appState.servers.isSearching ? "Looking…" : "Find My Library",
                systemImage: "dot.radiowaves.left.and.right"
            )
            .actionLabel()
        }
        .disabled(appState.servers.isSearching)
        .accessibilityIdentifier("findServerButton")
    }

    private var serverChoices: [DiscoveredServer] {
        var choices = Dictionary(
            uniqueKeysWithValues: appState.servers.saved.map {
                ($0.id, DiscoveredServer(id: $0.id, name: $0.name, address: $0.address, version: nil))
            }
        )
        for server in appState.servers.discovered {
            choices[server.id] = server
        }
        return choices.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}
