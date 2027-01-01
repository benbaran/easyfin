#if !os(tvOS)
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
    @State private var access = LibraryAccess.everything
    @State private var ready: Invitation?
    @State private var selected: LibraryMember?
    @State private var changing: LibraryMember?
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
                            accessButton(for: member)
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
                            accessButton(for: member)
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
        .navigationDestination(item: $changing) { MemberAccessView(member: $0) }
        .task {
            do {
                try await invitations.load()
            } catch {
                errorMessage = appState.handleFailure(error)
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
                VStack(alignment: .leading, spacing: 0) {
                    Text(member.name)
                    if canChoose, let access = member.access {
                        Text(invitations.summary(of: access))
                            .font(.subheadline)
                            .foregroundStyle(Style.detail)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "ellipsis")
                    .foregroundStyle(Style.detail)
            }
            .contentShape(Rectangle())
        }
    }

    /// With a single library, there's nothing to choose.
    private var canChoose: Bool { invitations.libraries.count > 1 }

    @ViewBuilder
    private func accessButton(for member: LibraryMember) -> some View {
        if canChoose {
            Button("Choose Libraries", systemImage: "rectangle.stack") { changing = member }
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
                .onChange(of: name) { errorMessage = nil }
                .accessibilityIdentifier("inviteNameField")
            if canChoose {
                NavigationLink {
                    PageList { LibraryPicker(libraries: invitations.libraries, access: $access) }
                        .alignedRows()
                        .screenTitle("Can Watch")
                } label: {
                    LabeledContent("Can Watch", value: invitations.summary(of: access))
                }
                .accessibilityIdentifier("invite-libraries")
            }
            problem
        } footer: {
            Text("They get their own profile in \(libraryName).")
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
                    access = .everything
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
        perform { ready = try await invitations.invite(name, toWatch: access) }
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
                errorMessage = appState.handleFailure(error)
            }
        }
    }
}
#endif
