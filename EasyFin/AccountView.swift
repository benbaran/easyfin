import SwiftUI

struct AccountView: View {
    @Environment(AppState.self) private var appState
    @State private var isConfirmingSignOut = false

    var body: some View {
        NavigationStack {
            List {
                if let session = appState.session {
                    Section("Signed in") {
                        LabeledContent("User", value: session.username)
                        LabeledContent("Server") {
                            Text(session.serverURL.absoluteString)
#if os(iOS)
                                .textSelection(.enabled)
#endif
                        }
                    }
                }

                Section {
                    Button("Sign Out", role: .destructive) {
                        isConfirmingSignOut = true
                    }
                }
            }
            .navigationTitle("Account")
            .confirmationDialog("Sign out of Jellyfin?", isPresented: $isConfirmingSignOut) {
                Button("Sign Out", role: .destructive) {
                    appState.signOut()
                }
            }
        }
    }
}
