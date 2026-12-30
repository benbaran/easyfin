#if os(iOS)
import CinewispCore
import SwiftUI

/// Invites someone, or says who can when this profile doesn't manage the library.
struct InviteView: View {
    @Environment(AppState.self) private var appState
    /// `nil` when the library didn't say.
    @State private var isAllowed: Bool?
    @State private var isChecking = true

    /// - Parameter isAllowed: What the library said before, if anything.
    init(isAllowed: Bool?) {
        _isAllowed = State(initialValue: isAllowed)
    }

    var body: some View {
        Group {
            if isAllowed == true {
                InvitationsView()
            } else if isAllowed == false {
                MessageView(
                    "This profile can't invite people",
                    systemImage: "person.badge.key",
                    message: "Only the person who manages \(appState.account.server?.name ?? "your library") can. If that's you, "
                        + "go back and switch to the profile you set it up with, or add it."
                )
                .accessibilityIdentifier("cannot-invite")
            } else if isChecking {
                LoadingStateView("Checking with your library…")
            } else {
                PrimaryErrorView(
                    title: "Couldn't check with your library",
                    message: "It isn't answering. Check your connection and try again."
                ) {
                    Task { await check() }
                }
            }
        }
        .screenTitle("Invite Someone")
        .task {
            // The answer may be different by now, unless it was already yes.
            if isAllowed != true {
                await check()
            }
        }
    }

    private func check() async {
        isChecking = true
        isAllowed = await appState.invitations.isAllowed() ?? isAllowed
        isChecking = false
    }
}

/// Makes a link that helps someone get the app and join the library.
private struct InvitationsView: View {
    @Environment(AppState.self) private var appState
    @State private var name = ""
    @State private var ready: Invitation?
    @State private var selected: LibraryMember?
    @State private var errorMessage: String?
    @State private var isWorking = false
    @FocusState private var isTyping: Bool

    private var invitations: InvitationsModel { appState.invitations }
    private var libraryName: String { appState.account.server?.name ?? "your library" }

    var body: some View {
        PageList {
            if let ready {
                readyInvitation(ready)
            } else {
                newInvitation
            }
            if !invitations.worksAnywhere {
                Section {
                    NavigationLink {
                        AwayAddressView()
                    } label: {
                        Label("Watch Away from Home", systemImage: "suitcase")
                    }
                    .accessibilityIdentifier("invite-away-address")
                } footer: {
                    Text("Invitations only work on your home Wi-Fi for now. Set this up first to share with people who live elsewhere.")
                        .foregroundStyle(Style.detail)
                }
            }
            if !invitations.waiting.isEmpty {
                Section(titled: "Waiting to Join") {
                    ForEach(invitations.waiting) { member in
                        choices(for: member) {
                            Button("Make a New Link", systemImage: "link") {
                                perform { ready = try await invitations.inviteAgain(member) }
                            }
                            Button("Cancel Invitation", systemImage: "trash", role: .destructive) {
                                selected = member
                            }
                        }
                        .accessibilityIdentifier("waiting-\(member.name)")
                    }
                }
            }
            if !invitations.joined.isEmpty {
                Section(titled: "Joined") {
                    ForEach(invitations.joined) { member in
                        choices(for: member) {
                            Button("Remove from Library", systemImage: "person.badge.minus", role: .destructive) {
                                selected = member
                            }
                        }
                        .accessibilityIdentifier("joined-\(member.name)")
                    }
                }
            }
        }
        .alignedRows()
        .disabled(isWorking)
        .task {
            do {
                try await invitations.load()
            } catch {
                errorMessage = appState.presentableMessage(for: error)
            }
        }
        .alert(
            question,
            isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
            presenting: selected
        ) { member in
            Button("Keep", role: .cancel) {}
            Button(member.hasJoined ? "Remove" : "Cancel Invitation", role: .destructive) {
                perform {
                    if member.hasJoined {
                        try await invitations.remove(member)
                    } else {
                        try await invitations.cancel(member)
                        if ready?.username == member.name {
                            ready = nil
                        }
                    }
                }
            }
        } message: { member in
            Text(member.hasJoined
                ? "They can't watch anymore. Their account, playlists, and what they've watched are deleted for good."
                : "Their link stops working.")
        }
    }

    private var question: String {
        let name = selected?.name ?? "this person"
        return selected?.hasJoined == true ? "Remove \(name) from \(libraryName)?" : "Cancel \(name)'s invitation?"
    }

    private func choices(for member: LibraryMember, @ViewBuilder _ actions: () -> some View) -> some View {
        Menu(content: actions) {
            HStack {
                Text(member.name)
                Spacer()
                Image(systemName: "ellipsis")
                    .foregroundStyle(Style.detail)
            }
            .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private var newInvitation: some View {
        Section {
            TextField("Their name", text: $name)
                .textContentType(.name)
                .autocorrectionDisabled()
                .focused($isTyping)
                .submitLabel(.done)
                .onSubmit(create)
                .accessibilityIdentifier("inviteNameField")
            problem
        } footer: {
            Text("They get their own profile and can watch everything in \(libraryName).")
                .foregroundStyle(Style.detail)
        }
        Section {
            FormButton("Create Invitation", isWorking: isWorking, action: create)
                .disabled(name.isEmpty)
                .accessibilityIdentifier("createInvitationButton")
        }
    }

    @ViewBuilder
    private func readyInvitation(_ invitation: Invitation) -> some View {
        Section {
            Label("\(invitation.username)'s invitation is ready", systemImage: "checkmark.circle.fill")
                .accessibilityIdentifier("invitationReady")
            problem
        } footer: {
            Text("The link explains how to get \(ClientIdentity.applicationName) and signs them in. Send it only to "
                + "\(invitation.username), because it works for whoever opens it first.")
                .foregroundStyle(Style.detail)
        }
        Section {
            VStack(spacing: Style.spacing) {
                if let link = invitation.link {
                    ShareLink(
                        item: link,
                        subject: Text("Join \(invitation.libraryName)"),
                        message: Text("You're invited to watch my movies and shows. Open this on your iPhone or iPad:")
                    ) {
                        Label("Send Invitation", systemImage: "square.and.arrow.up").actionLabel(fillsRow: true)
                    }
                    .prominentButton()
                    .accessibilityIdentifier("sendInvitationButton")
                }
                Button {
                    name = ""
                    ready = nil
                } label: {
                    Text("Invite Someone Else").actionLabel(fillsRow: true)
                }
                .quietButton()
                .accessibilityIdentifier("inviteAnotherButton")
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    @ViewBuilder
    private var problem: some View {
        if let errorMessage {
            MessageLabel(message: errorMessage)
        }
    }

    private func create() {
        guard !name.isEmpty else { return }
        isTyping = false
        perform { ready = try await invitations.invite(name) }
    }

    private func perform(_ action: @escaping () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        Task {
            defer { isWorking = false }
            do {
                try await action()
            } catch let error as InvitationError {
                errorMessage = error.errorDescription
            } catch {
                errorMessage = appState.presentableMessage(for: error)
            }
        }
    }
}

/// Opens an invitation: the guest chooses a password, and they're in.
struct AcceptInvitationView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var password = NewPassword()
    @State private var errorMessage: String?
    @State private var isWorking = false
    @FocusState private var focus: Field?
    let invitation: Invitation

    private enum Field {
        case password, repeated
    }

    var body: some View {
        NavigationStack {
            PageList {
                Section {
                    SecureField("Choose a password", text: $password.text)
                        .textContentType(.newPassword)
                        .focused($focus, equals: .password)
                        .submitLabel(.next)
                        .onSubmit { focus = .repeated }
                        .accessibilityIdentifier("newPasswordField")
                    SecureField("Type it again", text: $password.repeated)
                        .textContentType(.newPassword)
                        .focused($focus, equals: .repeated)
                        .submitLabel(.join)
                        .onSubmit(join)
                        .accessibilityIdentifier("repeatPasswordField")
                    if let errorMessage {
                        MessageLabel(message: errorMessage)
                    }
                } header: {
                    ListHeading(title: "Welcome, \(invitation.username)")
                } footer: {
                    Text("Use at least \(NewPassword.minimumLength) characters. To sign in on another device, "
                        + "you'll need this password and your name, \(invitation.username).")
                        .foregroundStyle(Style.detail)
                }
                Section {
                    FormButton("Join", isWorking: isWorking, action: join)
                        .disabled(!password.isFilledIn || isWorking)
                        .accessibilityIdentifier("joinButton")
                } footer: {
                    Text("Only join if you know who sent this.")
                        .foregroundStyle(Style.detail)
                }
            }
            .alignedRows()
            .screenTitle("Join \(invitation.libraryName)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isWorking)
                }
            }
        }
        // Closing it halfway could leave someone unsure which password counts.
        .interactiveDismissDisabled(isWorking)
        .onAppear { focus = .password }
    }

    private func join() {
        guard !isWorking else { return }
        if let problem = password.problem {
            errorMessage = problem.rawValue
            focus = problem == .tooShort ? .password : .repeated
            return
        }
        isWorking = true
        errorMessage = nil
        Task {
            defer { isWorking = false }
            do {
                try await appState.account.join(invitation, choosing: password.text)
                dismiss()
            } catch let error as InvitationError {
                errorMessage = error.errorDescription
            } catch {
                errorMessage = UserFacingError.message(for: error)
            }
        }
    }
}
#endif
