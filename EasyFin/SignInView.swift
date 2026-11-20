import SwiftUI

struct SignInView: View {
    @Environment(AppState.self) private var appState
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var resolvedServer: DiscoveredServer?
    @State private var quickConnectCode: String?
    @State private var isWorking = false
    @State private var isShowingServerOptions = false
    @State private var isShowingServerDetails = false
    @State private var localError: String?
    @State private var quickConnectTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    branding

                    if let resolvedServer {
                        selectedServer(resolvedServer)
                        authenticationOptions
                    } else if let discoveredServer = appState.automaticDiscoveryServer,
                              !isShowingServerOptions {
                        automaticDiscoveryConfirmation(discoveredServer)
                    } else {
                        discoveryOptions
                        manualServerEntry
                    }

                    if let message = localError ?? appState.errorMessage {
                        Text(message)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 560)
                    }
                }
                .padding()
            }
            .navigationTitle("Connect")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
        }
        .onDisappear {
            quickConnectTask?.cancel()
        }
        .task {
            await appState.discoverServers(automatic: true)
        }
    }

    private func automaticDiscoveryConfirmation(_ server: DiscoveredServer) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
            Text("We found your media server")
                .font(.title2.bold())
            VStack(spacing: 6) {
                Text(server.name)
                    .font(.headline)
                Button("Connection details") {
                    isShowingServerDetails = true
                }
                .font(.subheadline)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("showServerDetailsButton")
            }

            Button {
                Task { await select(server) }
            } label: {
                Text("Use This Server")
                    .bold()
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("confirmDiscoveredServerButton")

            Button("Not my server") {
                isShowingServerOptions = true
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("rejectDiscoveredServerButton")
        }
        .frame(maxWidth: 560)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .alert("Connection details", isPresented: $isShowingServerDetails) {
            Button("Done", role: .cancel) {}
        } message: {
            Text(server.address.absoluteString)
        }
    }

    private var branding: some View {
        VStack(spacing: 10) {
            Image(systemName: "play.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.purple)
            Text("EasyFin")
                .font(.largeTitle.bold())
            Text("Your movies, shows, and music on every screen.")
                .foregroundStyle(.secondary)
        }
        .padding(.top, 20)
    }

    @ViewBuilder
    private var discoveryOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Your servers")
                    .font(.headline)
                Spacer()
                if appState.isDiscoveringServers {
                    ProgressView()
                }
            }

            if serverChoices.isEmpty {
                Text("Look for a media server on this Wi-Fi network, or enter one manually. " +
                     "You can keep typing while we search.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(serverChoices) { candidate in
                    Button {
                        Task { await select(candidate) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(candidate.name)
                                    .font(.headline)
                                Text(candidate.address.absoluteString)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("server-\(candidate.id)")
                }
            }

            Button {
                Task { await appState.discoverServers() }
            } label: {
                Label("Find My Server", systemImage: "dot.radiowaves.left.and.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(appState.isDiscoveringServers)
            .accessibilityIdentifier("findServerButton")
        }
        .frame(maxWidth: 560)
    }

    private var manualServerEntry: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Enter a server manually", systemImage: "link")
                .font(.headline)
            TextField("Server address", text: $server)
                .accessibilityIdentifier("serverAddressField")
#if os(iOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
#endif
                .textContentType(.URL)
#if os(iOS)
                .textFieldStyle(.roundedBorder)
#endif
                .onSubmit {
                    Task { await resolveServer() }
                }

            Button {
                Task { await resolveServer() }
            } label: {
                if isWorking {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Continue")
                        .bold()
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(server.isEmpty || isWorking)
            .accessibilityIdentifier("continueButton")

            Text("If your server wasn't found, paste the address from the person who set it up.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 560)
    }

    private func selectedServer(_ candidate: DiscoveredServer) -> some View {
        VStack(spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Label(candidate.name, systemImage: "server.rack")
                        .font(.headline)
                    Text(candidate.address.absoluteString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Change") {
                    cancelQuickConnect()
                    resolvedServer = nil
                }
                .buttonStyle(.bordered)
            }
            .padding()
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
        .frame(maxWidth: 560)
    }

    @ViewBuilder
    private var authenticationOptions: some View {
        if let quickConnectCode {
            quickConnectView(code: quickConnectCode)
        } else {
            passwordSignIn
        }
    }

    private var passwordSignIn: some View {
        VStack(spacing: 16) {
            TextField("Username", text: $username)
                .accessibilityIdentifier("usernameField")
#if os(iOS)
                .textInputAutocapitalization(.never)
#endif
                .textContentType(.username)

            SecureField("Password", text: $password)
                .accessibilityIdentifier("passwordField")
                .textContentType(.password)

            Button {
                Task { await signIn() }
            } label: {
                if isWorking {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Sign In")
                        .bold()
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(username.isEmpty || password.isEmpty || isWorking)
            .accessibilityIdentifier("signInButton")

            Text("or")
                .foregroundStyle(.secondary)

            Button {
                Task { await beginQuickConnect() }
            } label: {
                Label("Use Quick Connect", systemImage: "qrcode")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isWorking)
            .accessibilityIdentifier("quickConnectButton")
        }
#if os(iOS)
        .textFieldStyle(.roundedBorder)
#endif
        .frame(maxWidth: 560)
    }

    private func quickConnectView(code: String) -> some View {
        VStack(spacing: 18) {
            Text("Quick Connect")
                .font(.title2.bold())
            Text(code)
                .font(.system(size: 42, weight: .bold, design: .rounded))
                .monospaced()
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
#if os(iOS)
                .textSelection(.enabled)
#endif
            Text("On a device already signed in to your media server, open Quick Connect and enter this code.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            ProgressView("Waiting for approval...")
            Button("Cancel", role: .cancel) {
                cancelQuickConnect()
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: 560)
    }

    private var serverChoices: [DiscoveredServer] {
        var choices = Dictionary(
            uniqueKeysWithValues: appState.savedServers.map {
                ($0.id, DiscoveredServer(id: $0.id, name: $0.name, address: $0.address, version: nil))
            }
        )
        for server in appState.discoveredServers {
            choices[server.id] = server
        }
        return choices.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func select(_ candidate: DiscoveredServer) async {
        isWorking = true
        localError = nil
        defer { isWorking = false }
        do {
            resolvedServer = try await appState.resolveServer(candidate.address.absoluteString)
            server = candidate.address.absoluteString
        } catch {
            localError = error.localizedDescription
        }
    }

    private func resolveServer() async {
        isWorking = true
        localError = nil
        defer { isWorking = false }
        do {
            resolvedServer = try await appState.resolveServer(server)
            server = resolvedServer?.address.absoluteString ?? server
        } catch {
            localError = error.localizedDescription
        }
    }

    private func signIn() async {
        isWorking = true
        localError = nil
        defer { isWorking = false }
        do {
            guard let resolvedServer else {
                throw JellyfinClientError.invalidServerURL
            }
            server = resolvedServer.address.absoluteString
            try await appState.signIn(server: server, username: username, password: password)
            password = ""
        } catch {
            localError = error.localizedDescription
        }
    }

    private func beginQuickConnect() async {
        guard let resolvedServer else { return }
        isWorking = true
        localError = nil
        defer { isWorking = false }
        do {
            let request = try await appState.beginQuickConnect(at: resolvedServer.address)
            quickConnectCode = request.code
            quickConnectTask = Task {
                do {
                    try await appState.completeQuickConnect(
                        at: resolvedServer.address,
                        secret: request.secret
                    )
                } catch is CancellationError {
                    // The user cancelled Quick Connect.
                } catch {
                    localError = error.localizedDescription
                    quickConnectCode = nil
                }
            }
        } catch {
            localError = error.localizedDescription
        }
    }

    private func cancelQuickConnect() {
        quickConnectTask?.cancel()
        quickConnectTask = nil
        quickConnectCode = nil
    }
}
