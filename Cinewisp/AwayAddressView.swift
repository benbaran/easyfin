import CinewispCore
import SwiftUI

/// Saves a second address, so the same library works at home and elsewhere without changing anything.
struct AwayAddressView: View {
    @Environment(AppState.self) private var appState
    @State private var savedAddress: URL?

    var body: some View {
        PageList {
            if let savedAddress {
                Section {
                    Label("Ready to use away from home", systemImage: "checkmark.circle.fill")
                    LabeledContent("Address", value: savedAddress.absoluteString)
                    Button("Remove This Address", role: .removalRow) {
                        appState.account.removeAwayAddress()
                        self.savedAddress = nil
                    }
                }
            } else {
                AddressForm(
                    hint: "Ask the person who set up your library for the address to use outside your home. "
                        + "\(ClientIdentity.applicationName) then switches by itself.",
                    identifier: "away-address"
                ) { address in
                    try await appState.account.setAwayAddress(address)
                    savedAddress = appState.account.server?.awayAddress
                }
            }
        }
        .alignedRows()
        .screenTitle("Watch Away from Home")
        .onAppear { savedAddress = appState.account.server?.awayAddress }
    }
}
