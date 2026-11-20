import SwiftUI

struct SignInView: View {
    @Environment(AppState.self) private var appState
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isSigningIn = false
    @State private var localError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    VStack(spacing: 10) {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 72))
                            .foregroundStyle(.purple)
                        Text("EasyFin")
                            .font(.largeTitle.bold())
                        Text("Your Jellyfin library, on iOS and Apple TV.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 28)

                    VStack(spacing: 16) {
                        TextField("Server address", text: $server)
#if os(iOS)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
#endif
                            .textContentType(.URL)

                        TextField("Username", text: $username)
#if os(iOS)
                            .textInputAutocapitalization(.never)
#endif
                            .textContentType(.username)

                        SecureField("Password", text: $password)
                            .textContentType(.password)
                    }
#if os(iOS)
                    .textFieldStyle(.roundedBorder)
#endif
                    .frame(maxWidth: 560)

                    Button {
                        Task { await signIn() }
                    } label: {
                        if isSigningIn {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        } else {
                            Text("Sign In")
                                .bold()
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(server.isEmpty || username.isEmpty || password.isEmpty || isSigningIn)
                    .frame(maxWidth: 560)

                    if let message = localError ?? appState.errorMessage {
                        Text(message)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 560)
                    }

                    Text("HTTP is supported for local Jellyfin servers.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("Connect")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
        }
    }

    private func signIn() async {
        isSigningIn = true
        localError = nil
        defer { isSigningIn = false }
        do {
            try await appState.signIn(server: server, username: username, password: password)
            password = ""
        } catch {
            localError = error.localizedDescription
        }
    }
}
