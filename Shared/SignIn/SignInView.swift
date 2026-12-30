import CinewispCore
#if os(tvOS)
import CoreImage.CIFilterBuiltins
#endif
import SwiftUI

struct SignInView: View {
    private enum SetupRoute: Hashable {
        /// Carries the chosen server so the pushed step never depends on
        /// view state that SwiftUI may not have refreshed yet.
        case signIn(DiscoveredServer)
    }

    private enum Field {
        case server
        case username
        case password
    }

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @FocusState private var focusedField: Field?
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
                VStack(spacing: Style.sectionSpacing) {
                    branding
                    if let message = localError ?? appState.account.errorMessage {
                        connectionError(message, title: "We couldn't connect")
                    }
                    if appState.servers.isSearching, !isShowingServerOptions {
                        initialDiscoveryProgress
                    } else if let discoveredServer = appState.servers.suggestion,
                              !isShowingServerOptions {
                        automaticDiscoveryConfirmation(discoveredServer)
                    } else {
                        discoveryOptions
                        manualServerEntry
                    }
                    HelpAndPrivacyButton()
                }
                .padding()
                .centeredInWindow()
            }
            .screenTitle("Connect")
            .hidesTitle()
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

#if !os(tvOS)
    private func signInStep(_ server: DiscoveredServer) -> some View {
        ScrollView {
            VStack(spacing: Style.sectionSpacing) {
                signInStepHeading(server)
                if let message = localError ?? appState.account.errorMessage {
                    connectionError(message, title: "We couldn't sign you in")
                }
                authenticationOptions
                HelpAndPrivacyButton()
            }
            .padding()
            .centeredInWindow()
        }
        .screenTitle("Sign In")
        .hidesTitle()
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
    /// Whether someone chooses from several libraries or types an address.
    private var showsServerOptions: Bool {
        isShowingServerOptions || (!appState.servers.isSearching && appState.servers.suggestion == nil)
    }

    private var tvOSBody: some View {
        ScrollView {
            VStack(spacing: Style.sectionSpacing) {
                // Makes room for the code, or for the address and its buttons.
                if resolvedServer == nil, !showsServerOptions {
                    branding
                }
                if let message = localError ?? appState.account.errorMessage {
                    connectionError(message, title: "We couldn't connect")
                }
                if let resolvedServer {
                    selectedServer(resolvedServer)
                    authenticationOptions
                } else if showsServerOptions {
                    discoveryOptions
                    manualServerEntry
                } else if let discoveredServer = appState.servers.suggestion, !appState.servers.isSearching {
                    automaticDiscoveryConfirmation(discoveredServer)
                } else {
                    initialDiscoveryProgress
                }
                if onCancel != nil {
                    cancelProfileSetupButton
                }
                HelpAndPrivacyButton()
            }
            .frame(maxWidth: .infinity)
        }
        .scrollClipDisabled()
        .onDisappear {
            cancelAuthentication()
        }
        .task {
            await appState.servers.search(automatic: true)
        }
    }
#endif

    private var initialDiscoveryProgress: some View {
        VStack(spacing: Style.rowSpacing) {
            ProgressView {
                Text("Looking for your library…")
                    .foregroundStyle(Style.detail)
            }
            Button {
                showManualServerOptions()
            } label: {
                Text("Enter Details Instead")
                    .actionLabel()
            }
            .quietButton()
            .accessibilityIdentifier("manualDuringDiscoveryButton")
        }
    }

    private func showManualServerOptions() {
        isShowingServerOptions = true
        AppState.samples?.finishDiscoveryAfterManualEntry()
    }

    private func automaticDiscoveryConfirmation(_ server: DiscoveredServer) -> some View {
        VStack(spacing: Style.rowSpacing) {
            Text("We found your library")
                .font(.headline)
            Button {
                Task { await select(server) }
            } label: {
                Text("Connect to \(server.name)")
                    .actionLabel()
            }
            .prominentButton()
            .accessibilityIdentifier("confirmDiscoveredServerButton")

            Button {
                isShowingServerOptions = true
            } label: {
                Text("Choose Another")
                    .actionLabel()
            }
            .quietButton()
            .accessibilityIdentifier("rejectDiscoveredServerButton")
            Button {
                isShowingServerDetails = true
            } label: {
                Text("Details")
                    .tapTarget()
            }
            .textButton()
            .accessibilityIdentifier("showServerDetailsButton")
        }
        .multilineTextAlignment(.center)
        .panel()
        .alert("Connection details", isPresented: $isShowingServerDetails) {
            Button("Done", role: .cancel) {}
        } message: {
            Text(server.address.absoluteString)
        }
    }

    private var branding: some View {
        VStack(spacing: Style.tightSpacing) {
            AppMark()
            Text(ClientIdentity.applicationName)
                .font(.title.bold())
            Text("Your movies, shows, and music.")
                .foregroundStyle(Style.detail)
        }
        .multilineTextAlignment(.center)
    }

    private func signInStepHeading(_ server: DiscoveredServer) -> some View {
        VStack(spacing: Style.tightSpacing) {
            Text("Sign in to \(server.name)")
                .font(.title2.bold())
            if quickConnectCode == nil {
                Text("Use the name and password you were given for this library.")
                    .foregroundStyle(Style.detail)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func connectionError(_ message: String, title: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Style.spacing) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: Style.tightSpacing) {
                Text(message == AccountModel.sessionExpiredMessage ? "Please sign in again" : title)
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Style.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .panel()
        .accessibilityIdentifier("connectionErrorMessage")
    }

    @ViewBuilder
    private var discoveryOptions: some View {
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
                        Task { await select(candidate) }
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

    private var manualServerEntry: some View {
        VStack(alignment: .leading, spacing: Style.rowSpacing) {
            Text("Type the address")
                .font(.headline)
            TextField("Library address", text: $server)
                .accessibilityIdentifier("serverAddressField")
                .focused($focusedField, equals: .server)
#if os(iOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
#endif
                .textContentType(.URL)
                .inputField()
                .onSubmit {
                    Task { await resolveServer() }
                }

            Button {
                Task { await resolveServer() }
            } label: {
                if isWorking {
                    ProgressView()
                        .actionLabel()
                } else {
                    Text("Continue")
                        .actionLabel()
                }
            }
            .quietButton()
            .disabled(isWorking)
            .accessibilityIdentifier("continueButton")

            Text("Ask the person who set up your library for its address.")
                .font(.footnote)
                .foregroundStyle(Style.detail)
        }
        .panel()
    }

    private func selectedServer(_ candidate: DiscoveredServer) -> some View {
        HStack(spacing: Style.cardSpacing) {
            Label(candidate.name, systemImage: "checkmark.circle.fill")
                .font(.headline)
                .accessibilityIdentifier("selectedServerRow")
            // The remote would land here once a code shows, where one press would throw the code away.
            if quickConnectCode == nil {
                Button("Change") {
                    cancelQuickConnect()
                    resolvedServer = nil
                }
                .accessibilityIdentifier("changeServerButton")
            }
        }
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
        VStack(spacing: Style.rowSpacing) {
            if isShowingPasswordSignIn {
                usernamePasswordFields
            } else {
                Text("Sign in with another device")
                    .font(.headline)
                Text("No typing needed. We'll show a short code for your phone or computer.")
                    .foregroundStyle(Style.detail)
                    .multilineTextAlignment(.center)

                Button {
                    authenticationTask = Task { await beginQuickConnect() }
                } label: {
                    Label("Show a Code", systemImage: "qrcode")
                        .actionLabel()
                }
                .prominentButton()
                .disabled(isWorking)
                .accessibilityIdentifier("quickConnectButton")

                Button("Use a Name and Password") {
                    isShowingPasswordSignIn = true
                }
            }
        }
        .panel()
#else
        VStack(spacing: Style.rowSpacing) {
            TextField("Username", text: $username)
                .accessibilityIdentifier("usernameField")
                .focused($focusedField, equals: .username)
#if os(iOS)
                .textInputAutocapitalization(.never)
#endif
                .textContentType(.username)
                .submitLabel(.next)
                .onSubmit { focusedField = .password }
                .inputField()

            SecureField("Password", text: $password)
                .accessibilityIdentifier("passwordField")
                .focused($focusedField, equals: .password)
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit(startSigningIn)
                .inputField()

            Button(action: startSigningIn) {
                if isWorking {
                    ProgressView()
                        .actionLabel()
                } else {
                    Text("Sign In")
                        .actionLabel()
                }
            }
            .prominentButton()
            .disabled(isWorking)
            .accessibilityIdentifier("signInButton")

            Button {
                withAnimation(reducesMotion ? nil : .default) {
                    isShowingMoreSignInOptions.toggle()
                }
            } label: {
                Text(isShowingMoreSignInOptions ? "Hide Other Options" : "More Sign-In Options")
                    .tapTarget()
            }
            .textButton()
            .accessibilityIdentifier("moreSignInOptionsButton")

            if isShowingMoreSignInOptions {
                Button {
                    authenticationTask = Task { await beginQuickConnect() }
                } label: {
                    Label("Use a Code Instead", systemImage: "qrcode")
                        .actionLabel()
                }
                .quietButton()
                .disabled(isWorking)
                .accessibilityIdentifier("quickConnectButton")
            }
        }
        .panel()
#endif
    }

    private var usernamePasswordFields: some View {
        VStack(spacing: Style.rowSpacing) {
            TextField("Username", text: $username)
                .accessibilityIdentifier("usernameField")
                .focused($focusedField, equals: .username)
                .submitLabel(.next)
                .onSubmit { focusedField = .password }
            SecureField("Password", text: $password)
                .accessibilityIdentifier("passwordField")
                .focused($focusedField, equals: .password)
                .submitLabel(.go)
                .onSubmit(startSigningIn)
            Button(action: startSigningIn) {
                Text("Sign In")
                    .actionLabel()
            }
            .prominentButton()
            .disabled(isWorking)
            .accessibilityIdentifier("signInButton")
            Button("Use a Code Instead") {
                isShowingPasswordSignIn = false
            }
        }
    }

    private func quickConnectView(code: String) -> some View {
        VStack(spacing: Style.rowSpacing) {
#if os(tvOS)
            HStack(spacing: Style.cardSpacing) {
                if let link = DeviceApproval.link(code: code) {
                    ScannablePicture(link: link)
                }
                VStack(alignment: .leading, spacing: Style.rowSpacing) {
                    Text("Scan with your iPhone or iPad")
                        .font(.headline)
                    Text(code)
                        .font(.largeTitle.bold())
                        .monospaced()
                    Text("Or type the code in \(ClientIdentity.applicationName) there: Profile, then Sign In Another Device.")
                        .foregroundStyle(Style.detail)
                }
            }
            Text("No iPhone or iPad? Sign in to your library in a web browser and open Quick Connect.")
                .font(.footnote)
                .foregroundStyle(Style.detail)
                .multilineTextAlignment(.center)
#else
            Text("Enter this code on another device")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(code)
                .font(.largeTitle.bold())
                .monospaced()
                .textSelection(.enabled)
            Text("In \(ClientIdentity.applicationName) on a device that's signed in, go to Profile and choose "
                + "Sign In Another Device. In a web browser, sign in to your library and open Quick Connect.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Style.detail)
#endif
            HStack(spacing: Style.spacing) {
                ProgressView()
                Text("Waiting for approval…")
                    .foregroundStyle(Style.detail)
            }
            .accessibilityElement(children: .combine)
            Button(onCancel == nil ? "Cancel" : "Back to sign-in", role: .cancel) {
                cancelQuickConnect()
            }
            .quietButton()
        }
        .panel()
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
#if !os(tvOS)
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
        // Goes to the empty field, which explains more than a faint button would.
        guard !server.isEmpty else {
            focusedField = .server
            return
        }
        isWorking = true
        localError = nil
        defer { isWorking = false }
        do {
            let resolved = try await appState.servers.resolve(server)
            appState.account.errorMessage = nil
            resolvedServer = resolved
            server = resolved.address.absoluteString
#if !os(tvOS)
            setupPath.append(.signIn(resolved))
#endif
        } catch {
            localError = UserFacingError.message(for: error)
        }
    }

    private func startSigningIn() {
        guard !isWorking else { return }
        authenticationTask = Task { await signIn() }
    }

    private func signIn() async {
        guard !username.isEmpty else {
            focusedField = .username
            return
        }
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
        } catch JellyfinClientError.unauthorized where password.isEmpty {
            // Some people have no password, so it's only asked for when it's needed.
            localError = "Check the name, and type the password too if there is one."
            focusedField = .password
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

#if os(tvOS)
/// A link that a phone's camera can open.
private struct ScannablePicture: View {
    let link: URL

    var body: some View {
        if let picture {
            Image(decorative: picture, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: Style.scannableSize, height: Style.scannableSize)
                .padding(Style.spacing)
                // Cameras need a light border around it.
                .background(.white, in: RoundedRectangle(cornerRadius: Style.cornerRadius))
        }
    }

    private var picture: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(link.absoluteString.utf8)
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}
#endif
