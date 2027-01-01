import CinewispCore
import SwiftUI

struct SignInView: View {
    private enum SetupRoute: Hashable {
        /// Carries the chosen server so the pushed step never depends on
        /// view state that SwiftUI may not have refreshed yet.
        case signIn(DiscoveredServer)
    }

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @FocusState private var focusedField: SignInModel.Field?
    @State private var model = SignInModel()
    @State private var isShowingServerOptions = false
    @State private var isShowingPasswordSignIn = false
    @State private var isShowingMoreSignInOptions = false
    @State private var setupPath: [SetupRoute] = []
    private let onCancel: (() -> Void)?

    init(onCancel: (() -> Void)? = nil) {
        self.onCancel = onCancel
    }

    var body: some View {
        steps
            .onDisappear { model.cancel() }
            .onChange(of: model.missingField) { _, field in
                guard let field else { return }
                focusedField = field
                model.missingField = nil
            }
            .task {
                await appState.servers.search(automatic: true)
            }
    }

    @ViewBuilder
    private var steps: some View {
#if os(tvOS)
        tvOSBody
#else
        NavigationStack(path: $setupPath) {
            ScrollView {
                VStack(spacing: Style.sectionSpacing) {
                    SignInHeader()
                    if let message = model.errorMessage ?? appState.account.errorMessage {
                        ConnectionProblem(message: message, title: "We couldn't connect")
                    }
                    if appState.servers.isSearching, !isShowingServerOptions {
                        initialDiscoveryProgress
                    } else if let discoveredServer = appState.servers.suggestion,
                              !isShowingServerOptions {
                        FoundLibrary(server: discoveredServer) {
                            Task { await connect(to: discoveredServer) }
                        } onChooseAnother: {
                            isShowingServerOptions = true
                        }
                    } else {
                        LibraryChoices { candidate in
                            Task { await connect(to: candidate) }
                        }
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
#endif
    }

#if !os(tvOS)
    private func signInStep(_ server: DiscoveredServer) -> some View {
        ScrollView {
            VStack(spacing: Style.sectionSpacing) {
                signInStepHeading(server)
                if let message = model.errorMessage ?? appState.account.errorMessage {
                    ConnectionProblem(message: message, title: "We couldn't sign you in")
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
        .onDisappear { model.cancel() }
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
                if model.library == nil, !showsServerOptions {
                    SignInHeader()
                }
                if let message = model.errorMessage ?? appState.account.errorMessage {
                    ConnectionProblem(message: message, title: "We couldn't connect")
                }
                if let library = model.library {
                    selectedServer(library)
                    authenticationOptions
                } else if showsServerOptions {
                    LibraryChoices { candidate in
                        Task { await connect(to: candidate) }
                    }
                    manualServerEntry
                } else if let discoveredServer = appState.servers.suggestion, !appState.servers.isSearching {
                    FoundLibrary(server: discoveredServer) {
                        Task { await connect(to: discoveredServer) }
                    } onChooseAnother: {
                        isShowingServerOptions = true
                    }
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
    }

    private func signInStepHeading(_ server: DiscoveredServer) -> some View {
        VStack(spacing: Style.tightSpacing) {
            Text("Sign in to \(server.name)")
                .font(.title2.bold())
            if model.code == nil {
                Text("Use the name and password you were given for this library.")
                    .foregroundStyle(Style.detail)
            }
        }
        .multilineTextAlignment(.center)
    }

    private var manualServerEntry: some View {
        VStack(alignment: .leading, spacing: Style.rowSpacing) {
            Text("Type the address")
                .font(.headline)
            TextField("Library address", text: $model.address)
                .accessibilityIdentifier("serverAddressField")
                .focused($focusedField, equals: .address)
#if os(iOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
#endif
                .textContentType(.URL)
                .inputField()
                .onSubmit {
                    Task { await connectToTypedAddress() }
                }

            Button {
                Task { await connectToTypedAddress() }
            } label: {
                if model.isWorking {
                    ProgressView()
                        .actionLabel()
                } else {
                    Text("Continue")
                        .actionLabel()
                }
            }
            .quietButton()
            .disabled(model.isWorking)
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
            if model.code == nil {
                Button("Change") {
                    model.chooseAnotherLibrary()
                }
                .accessibilityIdentifier("changeServerButton")
            }
        }
    }

    @ViewBuilder
    private var authenticationOptions: some View {
        if let code = model.code {
            SignInCodeView(
                code: code,
                cancelTitle: onCancel == nil ? "Cancel" : "Back to sign-in",
                onCancel: model.forgetCode
            )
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
                    model.showCode(appState: appState)
                } label: {
                    Label("Show a Code", systemImage: "qrcode")
                        .actionLabel()
                }
                .prominentButton()
                .disabled(model.isWorking)
                .accessibilityIdentifier("quickConnectButton")

                Button("Use a Name and Password") {
                    isShowingPasswordSignIn = true
                }
            }
        }
        .panel()
#else
        VStack(spacing: Style.rowSpacing) {
            TextField("Username", text: $model.username)
                .accessibilityIdentifier("usernameField")
                .focused($focusedField, equals: .username)
#if os(iOS)
                .textInputAutocapitalization(.never)
#endif
                .textContentType(.username)
                .submitLabel(.next)
                .onSubmit { focusedField = .password }
                .inputField()

            SecureField("Password", text: $model.password)
                .accessibilityIdentifier("passwordField")
                .focused($focusedField, equals: .password)
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit(signIn)
                .inputField()

            Button(action: signIn) {
                if model.isWorking {
                    ProgressView()
                        .actionLabel()
                } else {
                    Text("Sign In")
                        .actionLabel()
                }
            }
            .prominentButton()
            .disabled(model.isWorking)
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
                    model.showCode(appState: appState)
                } label: {
                    Label("Use a Code Instead", systemImage: "qrcode")
                        .actionLabel()
                }
                .quietButton()
                .disabled(model.isWorking)
                .accessibilityIdentifier("quickConnectButton")
            }
        }
        .panel()
#endif
    }

    private var usernamePasswordFields: some View {
        VStack(spacing: Style.rowSpacing) {
            TextField("Username", text: $model.username)
                .accessibilityIdentifier("usernameField")
                .focused($focusedField, equals: .username)
                .submitLabel(.next)
                .onSubmit { focusedField = .password }
            SecureField("Password", text: $model.password)
                .accessibilityIdentifier("passwordField")
                .focused($focusedField, equals: .password)
                .submitLabel(.go)
                .onSubmit(signIn)
            Button(action: signIn) {
                Text("Sign In")
                    .actionLabel()
            }
            .prominentButton()
            .disabled(model.isWorking)
            .accessibilityIdentifier("signInButton")
            Button("Use a Code Instead") {
                isShowingPasswordSignIn = false
            }
        }
    }

    private var cancelProfileSetupButton: some View {
        Button("Cancel") {
            model.cancel()
            onCancel?()
        }
        .accessibilityIdentifier("cancelProfileSetupButton")
    }

    private func connect(to candidate: DiscoveredServer) async {
        guard let library = await model.connect(to: candidate, appState: appState) else { return }
#if os(tvOS)
        if appState.account.session == nil {
            model.showCode(appState: appState)
        }
#endif
        open(library)
    }

    private func connectToTypedAddress() async {
        guard let library = await model.connectToTypedAddress(appState: appState) else { return }
        open(library)
    }

    private func open(_ library: DiscoveredServer) {
#if !os(tvOS)
        // A second press during the animation would open the page twice.
        guard setupPath.isEmpty else { return }
        setupPath.append(.signIn(library))
#endif
    }

    private func signIn() {
        model.signIn(appState: appState)
    }
}
