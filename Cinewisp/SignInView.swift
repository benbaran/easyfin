import SwiftUI

struct SignInView: View {
    private enum SetupRoute: Hashable {
        /// Carries the chosen server so the pushed step never depends on
        /// view state that SwiftUI may not have refreshed yet.
        case signIn(DiscoveredServer)
    }

    @Environment(AppState.self) private var appState
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var resolvedServer: DiscoveredServer?
    @State private var quickConnectCode: String?
    @State private var isWorking = false
    @State private var isShowingServerOptions = false
    @State private var isShowingServerDetails = false
    @State private var isShowingPasswordSignIn = false
    @State private var isShowingMoreSignInOptions = false
    @State private var localError: String?
    @State private var authenticationTask: Task<Void, Never>?
    @State private var quickConnectTask: Task<Void, Never>?
    @State private var setupPath: [SetupRoute] = []
    private let onCancel: (() -> Void)?

    init(onCancel: (() -> Void)? = nil) {
        self.onCancel = onCancel
    }

    var body: some View {
#if os(tvOS)
        tvOSBody
#else
        NavigationStack(path: $setupPath) {
            ScrollView {
                VStack(spacing: 24) {
                    branding
                    if appState.servers.isSearching, !isShowingServerOptions {
                        initialDiscoveryProgress
                    } else if let discoveredServer = appState.servers.suggestion,
                              !isShowingServerOptions {
                        automaticDiscoveryConfirmation(discoveredServer)
                    } else {
                        discoveryOptions
                        manualServerEntry
                    }

                    if let message = localError ?? appState.account.errorMessage {
                        connectionError(message, title: "We couldn't connect")
                    }
                    HelpAndPrivacyButton()
                }
                .padding()
            }
            .navigationTitle("Connect")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if onCancel != nil {
                    ToolbarItem(placement: .cancellationAction) {
                        cancelProfileSetupButton
                    }
                }
            }
            .navigationDestination(for: SetupRoute.self) { route in
                switch route {
                case .signIn(let server):
                    signInStep(server)
                }
            }
        }

        .onDisappear {
            cancelAuthentication()
        }
        .task {
            await appState.servers.search(automatic: true)
        }
#endif
    }

#if os(iOS)
    private func signInStep(_ server: DiscoveredServer) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                signInStepHeading(server)
                authenticationOptions
                if let message = localError ?? appState.account.errorMessage {
                    connectionError(message, title: "We couldn't sign you in")
                }
                HelpAndPrivacyButton()
            }
            .padding()
        }
        .navigationTitle("Sign In")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if onCancel != nil {
                ToolbarItem(placement: .cancellationAction) {
                    cancelProfileSetupButton
                }
            }
        }
        .onDisappear {
            cancelAuthentication()
        }
    }
#endif

#if os(tvOS)
    private var tvOSBody: some View {
        ZStack {
            cinematicBackground
            HStack(spacing: 88) {
                tvOSBranding
                    .frame(width: 540, alignment: .leading)

                ScrollView {
                    VStack(spacing: 28) {
                        if let resolvedServer {
                            selectedServer(resolvedServer)
                            authenticationOptions
                        } else if appState.servers.isSearching, !isShowingServerOptions {
                            initialDiscoveryProgress
                        } else if let discoveredServer = appState.servers.suggestion,
                                  !isShowingServerOptions {
                            automaticDiscoveryConfirmation(discoveredServer)
                        } else {
                            discoveryOptions
                            manualServerEntry
                        }

                        if let message = localError ?? appState.account.errorMessage {
                            Text(message)
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 620)
                        }

                        if onCancel != nil {
                            cancelProfileSetupButton
                        }
                        HelpAndPrivacyButton()
                    }
                    .padding(.vertical, 80)
                }
                .frame(width: 640)
                .scrollClipDisabled()
            }
            .frame(maxWidth: 1600)
            .padding(.horizontal, 120)
        }
        .ignoresSafeArea()
        .onDisappear {
            cancelAuthentication()
        }
        .task {
            await appState.servers.search(automatic: true)
        }
    }

    private var cinematicBackground: some View {
        ZStack {
            LinearGradient(
                colors: [.black, Color(red: 0.06, green: 0.02, blue: 0.09), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(Color.purple.opacity(0.24))
                .blur(radius: 120)
                .frame(width: 700, height: 700)
                .offset(x: -620, y: -300)
            Circle()
                .fill(Color.blue.opacity(0.12))
                .blur(radius: 120)
                .frame(width: 900, height: 900)
                .offset(x: 700, y: 360)
        }
    }

    private var initialDiscoveryProgress: some View {
#if os(tvOS)
        VStack(spacing: 26) {
            ProgressView()
                .scaleEffect(1.3)
            Text("Looking for your media server…")
                .font(.title2.weight(.semibold))
            Text("This should only take a moment.")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.6))
            Button("Enter details instead") {
                showManualServerOptions()
            }
            .accessibilityIdentifier("manualDuringDiscoveryButton")
        }
        .frame(width: 620)
        .foregroundStyle(.white)
#else
        VStack(spacing: 18) {
            ProgressView()
                .controlSize(.large)
            Text("Looking for your media server…")
                .font(.title3.weight(.semibold))
            Text("This should only take a moment.")
                .foregroundStyle(.secondary)
            Button("Enter details instead") {
                showManualServerOptions()
            }
            .accessibilityIdentifier("manualDuringDiscoveryButton")
        }
        .padding(.vertical, 48)
        .frame(maxWidth: 560)
#endif
    }

    private var tvOSBranding: some View {
        VStack(alignment: .leading, spacing: 24) {
            Image(systemName: "play.circle.fill")
                .font(.system(size: 112))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.pink, .purple],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .symbolRenderingMode(.multicolor)
            Text(ClientIdentity.applicationName)
                .font(.system(size: 88, weight: .bold, design: .rounded))
            Text("Everything you love.\nOne simple screen.")
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(.white.opacity(0.82))
                .lineSpacing(5)
            Text("Your movies, shows, and music are ready to play.")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 8)
        }
        .foregroundStyle(.white)
    }
#endif

#if os(iOS)
    private var initialDiscoveryProgress: some View {
        VStack(spacing: 18) {
            ProgressView()
                .controlSize(.large)
            Text("Looking for your media server…")
                .font(.title3.weight(.semibold))
            Text("This should only take a moment.")
                .foregroundStyle(.secondary)
            Button("Enter details instead") {
                showManualServerOptions()
            }
            .accessibilityIdentifier("manualDuringDiscoveryButton")
        }
        .padding(.vertical, 48)
        .frame(maxWidth: 560)
    }
#endif

    private func showManualServerOptions() {
        isShowingServerOptions = true
        AppState.samples?.finishDiscoveryAfterManualEntry()
    }

    private func automaticDiscoveryConfirmation(_ server: DiscoveredServer) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
            Text("We found your media server")
#if os(tvOS)
                .font(.system(size: 48, weight: .bold))
#else
                .font(.title2.bold())
#endif
            VStack(spacing: 6) {
                Text(server.name)
                    .font(.title3.weight(.semibold))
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
            .tint(.white)
            .foregroundStyle(.black)
            .accessibilityIdentifier("confirmDiscoveredServerButton")

            Button("Not my server") {
                isShowingServerOptions = true
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("rejectDiscoveredServerButton")
        }
#if os(tvOS)
        .frame(width: 580)
        .padding(42)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 28))
#else
        .frame(maxWidth: 560)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
#endif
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
            Text(ClientIdentity.applicationName)
                .font(.largeTitle.bold())
            Text("Your movies, shows, and music on every screen.")
                .foregroundStyle(.secondary)
        }
        .padding(.top, 20)
    }

    private func signInStepHeading(_ server: DiscoveredServer) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.system(size: 58))
                .foregroundStyle(.purple)
            Text("Sign in to \(server.name)")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
            Text("Enter the name and password you use for this media server.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 24)
    }

    private func connectionError(_ message: String, title: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
                .font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text(message == AccountModel.sessionExpiredMessage ? "Please sign in again" : title)
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding()
        .frame(maxWidth: 620)
        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityIdentifier("connectionErrorMessage")
    }

    @ViewBuilder
    private var discoveryOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Your servers")
                    .font(.headline)
                Spacer()
                if appState.servers.isSearching {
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
                Task { await appState.searchForServers() }
            } label: {
                Label("Find My Server", systemImage: "dot.radiowaves.left.and.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(appState.servers.isSearching)
            .accessibilityIdentifier("findServerButton")
        }
#if os(tvOS)
        .frame(width: 620)
        .padding(36)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 28))
        .foregroundStyle(.white)
#else
        .frame(maxWidth: 560)
#endif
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
#if os(tvOS)
        .frame(width: 620)
        .padding(36)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 28))
        .foregroundStyle(.white)
#else
        .frame(maxWidth: 560)
#endif
    }

    private func selectedServer(_ candidate: DiscoveredServer) -> some View {
        VStack(spacing: 14) {
            Label("Continue with \(candidate.name)", systemImage: "checkmark.circle.fill")
#if os(tvOS)
                .font(.title2.weight(.semibold))
#else
                .font(.headline)
#endif
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("selectedServerRow")

            Button("Change") {
                cancelQuickConnect()
                resolvedServer = nil
#if os(iOS)
                if !setupPath.isEmpty {
                    setupPath.removeLast()
                }
#endif
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("changeServerButton")
        }
#if os(tvOS)
        .frame(width: 620)
        .foregroundStyle(.white)
#else
        .frame(maxWidth: 560)
#endif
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
#if os(tvOS)
        VStack(spacing: 24) {
            if isShowingPasswordSignIn {
                usernamePasswordFields
            } else {
                Text("Sign in with another device")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                Text("No typing needed. We'll show a short code for your phone or computer.")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.65))
                    .multilineTextAlignment(.center)

                Button {
                    authenticationTask = Task { await beginQuickConnect() }
                } label: {
                    Label("Use Quick Connect", systemImage: "qrcode")
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
                .disabled(isWorking)
                .accessibilityIdentifier("quickConnectButton")

                Button("Use a username instead") {
                    isShowingPasswordSignIn = true
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(width: 620)
#else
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
                authenticationTask = Task { await signIn() }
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

            Button(isShowingMoreSignInOptions ? "Hide other options" : "More sign-in options") {
                withAnimation {
                    isShowingMoreSignInOptions.toggle()
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("moreSignInOptionsButton")

            if isShowingMoreSignInOptions {
                Button {
                    authenticationTask = Task { await beginQuickConnect() }
                } label: {
                    Label("Use a code instead", systemImage: "qrcode")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(isWorking)
                .accessibilityIdentifier("quickConnectButton")
            }
        }
#if os(iOS)
        .textFieldStyle(.roundedBorder)
#endif
        .frame(maxWidth: 560)
#endif
    }

    private var usernamePasswordFields: some View {
        VStack(spacing: 20) {
            TextField("Username", text: $username)
                .accessibilityIdentifier("usernameField")
            SecureField("Password", text: $password)
                .accessibilityIdentifier("passwordField")
            Button {
                authenticationTask = Task { await signIn() }
            } label: {
                Text("Sign In")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(username.isEmpty || password.isEmpty || isWorking)
            .accessibilityIdentifier("signInButton")
            Button("Use Quick Connect instead") {
                isShowingPasswordSignIn = false
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
    }

    private func quickConnectView(code: String) -> some View {
        VStack(spacing: 18) {
            Text("Enter this code on another device")
#if os(tvOS)
                .font(.system(size: 42, weight: .bold))
#else
                .font(.title2.bold())
#endif
            Text(code)
                .font(.system(size: codeSize, weight: .bold, design: .rounded))
                .monospaced()
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
#if os(iOS)
                .textSelection(.enabled)
#endif
            Text("On your phone or computer, sign in to your media server, open Quick Connect, and enter this code.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            ProgressView("Waiting for approval...")
            Button(onCancel == nil ? "Cancel" : "Back to sign-in", role: .cancel) {
                cancelQuickConnect()
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: tvOSWidth)
    }

#if os(tvOS)
    private var tvOSWidth: CGFloat { 620 }
    private var codeSize: CGFloat { 72 }
#else
    private var tvOSWidth: CGFloat { 560 }
    private var codeSize: CGFloat { 42 }
#endif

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

    private var cancelProfileSetupButton: some View {
        Button("Cancel") {
            cancelAuthentication()
            onCancel?()
        }
        .accessibilityIdentifier("cancelProfileSetupButton")
    }

    private func select(_ candidate: DiscoveredServer) async {
        isWorking = true
        localError = nil
        defer { isWorking = false }
        do {
            let resolved = try await appState.servers.resolve(candidate.address.absoluteString)
            appState.account.errorMessage = nil
            resolvedServer = resolved
            server = candidate.address.absoluteString
#if os(iOS)
            setupPath.append(.signIn(resolved))
#endif
#if os(tvOS)
            if appState.account.session == nil {
                await beginQuickConnect()
            }
#endif
        } catch {
            localError = UserFacingError.message(for: error)
        }
    }

    private func resolveServer() async {
        isWorking = true
        localError = nil
        defer { isWorking = false }
        do {
            let resolved = try await appState.servers.resolve(server)
            appState.account.errorMessage = nil
            resolvedServer = resolved
            server = resolved.address.absoluteString
#if os(iOS)
            setupPath.append(.signIn(resolved))
#endif
        } catch {
            localError = UserFacingError.message(for: error)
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
            try await appState.account.signIn(server: server, username: username, password: password)
            password = ""
        } catch {
            if !UserFacingError.isCancellation(error) {
                localError = UserFacingError.message(for: error)
            }
        }
    }

    private func beginQuickConnect() async {
        guard let resolvedServer else { return }
        isWorking = true
        localError = nil
        defer { isWorking = false }
        do {
            let request = try await appState.account.beginQuickConnect(at: resolvedServer.address)
            try Task.checkCancellation()
            quickConnectCode = request.code
            quickConnectTask = Task {
                do {
                    try await appState.account.completeQuickConnect(
                        at: resolvedServer.address,
                        secret: request.secret
                    )
                } catch is CancellationError {
                    // The user cancelled Quick Connect.
                } catch {
                    localError = UserFacingError.message(for: error)
                    quickConnectCode = nil
                }
            }
        } catch {
            if !UserFacingError.isCancellation(error) {
                localError = UserFacingError.message(for: error)
            }
        }
    }

    private func cancelAuthentication() {
        authenticationTask?.cancel()
        authenticationTask = nil
        cancelQuickConnect()
    }

    private func cancelQuickConnect() {
        quickConnectTask?.cancel()
        quickConnectTask = nil
        quickConnectCode = nil
    }
}
