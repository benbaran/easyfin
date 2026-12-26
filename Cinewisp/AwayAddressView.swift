import SwiftUI

/// Saves a second address, so the same library works at home and elsewhere without changing anything.
struct AwayAddressView: View {
    @Environment(AppState.self) private var appState
    @State private var address = ""
    @State private var savedAddress: URL?
    @State private var errorMessage: String?
    @State private var isSaving = false

    var body: some View {
        List {
            if let savedAddress {
                Section {
                    Label("Ready to use away from home", systemImage: "checkmark.circle.fill")
                    LabeledContent("Address", value: savedAddress.absoluteString)
                    Button("Remove This Address", role: .destructive) {
                        appState.account.removeAwayAddress()
                        self.savedAddress = nil
                    }
                }
            } else {
                Section {
                    TextField("Library address", text: $address)
                        .textContentType(.URL)
#if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
#endif
                        .onSubmit(save)
                        .accessibilityIdentifier("away-address-field")
                    Button(action: save) {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(address.isEmpty || isSaving)
                    .accessibilityIdentifier("away-address-save")
                } footer: {
                    Text("Ask the person who set up your library for the address to use outside your home. "
                        + "\(ClientIdentity.applicationName) then switches by itself.")
                        .foregroundStyle(Style.detail)
                }
                if let errorMessage {
                    MessageLabel(message: errorMessage)
                }
            }
        }
        .alignedRows()
        .screenTitle("Away From Home")
        .onAppear { savedAddress = appState.account.server?.awayAddress }
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                try await appState.account.setAwayAddress(address)
                savedAddress = appState.account.server?.awayAddress
            } catch {
                errorMessage = (error as? AwayAddressError)?.errorDescription ?? UserFacingError.message(for: error)
            }
        }
    }
}
