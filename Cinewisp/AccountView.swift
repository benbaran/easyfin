import SwiftUI

struct AccountView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingSignOut = false
    @State private var isAddingProfile = false
    @State private var openProfileID: String?
#if os(iOS)
    @State private var canInvite = false
    /// Whether someone else looks after the library, and so after this person's account.
    @State private var isGuest = false
#endif
    @State private var autoplaysNextEpisode = true
    @State private var videoQuality: VideoQuality = .automatic
    private let preferencesStore = PlaybackPreferencesStore()

    var body: some View {
        NavigationStack {
            PageList {
                if let message = appState.account.errorMessage {
                    Section(titled: "Notice") {
                        MessageLabel(message: message)
                    }
                }

                if !appState.account.savedProfiles.isEmpty {
                    Section(titled: "Profiles") {
                        ForEach(appState.account.savedProfiles) { profile in
                            profileRow(profile)
                        }
                        Button {
                            isAddingProfile = true
                        } label: {
                            Label("Add Another Profile", systemImage: "person.badge.plus")
                        }
                        .accessibilityIdentifier("add-profile")
#if os(iOS)
                        if appState.account.session != nil {
                            NavigationLink {
                                ApproveDeviceForm()
                            } label: {
                                Label("Sign In Another Device", systemImage: "appletv")
                            }
                            .accessibilityIdentifier("approve-device")
                        }
                        if canInvite {
                            NavigationLink {
                                InviteView()
                            } label: {
                                Label("Invite Someone", systemImage: "envelope")
                            }
                            .accessibilityIdentifier("invite-someone")
                        }
#endif
                    }
                }

                Section {
                    Toggle(isOn: $autoplaysNextEpisode) {
                        Label("Play Next Episode Automatically", systemImage: "play.square.stack")
                    }
                    .tint(.green)
                    .accessibilityIdentifier("autoplay-toggle")
                    .onChange(of: autoplaysNextEpisode) { _, isOn in
                        preferencesStore.update { $0.autoplaysNextEpisode = isOn }
                    }
                    Picker(selection: $videoQuality) {
                        ForEach(VideoQuality.allCases) { quality in
                            Text(quality.title).tag(quality)
                        }
                    } label: {
                        Label("Video Quality", systemImage: "slider.horizontal.3")
                    }
#if os(tvOS)
                    // Apple TV would otherwise show the choices without saying what they're for.
                    .pickerStyle(.navigationLink)
#endif
                    .accessibilityIdentifier("video-quality-picker")
                    .onChange(of: videoQuality) { _, quality in
                        preferencesStore.update { $0.videoQuality = quality }
                    }
                    if appState.account.server != nil {
                        NavigationLink {
                            AwayAddressView()
                        } label: {
                            Label("Watch Away From Home", systemImage: "suitcase")
                        }
                        .accessibilityIdentifier("away-address")
                    }
                } header: {
                    ListHeading(title: "Watching")
                } footer: {
                    Text("Video Quality: \(videoQuality.explanation)").foregroundStyle(Style.detail)
                }

                PurchaseSection()

                Section(titled: "Help") {
#if os(iOS)
                    HelpAndPrivacyLinks()
#else
                    HelpAndPrivacyButton()
#endif
                }

                if let session = appState.account.session {
                    Section(titled: "Account") {
                        Button(role: .removalRow) {
                            isConfirmingSignOut = true
                        } label: {
                            Label("Sign Out of All Profiles", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    }
#if os(iOS)
                    if isGuest {
                        accountDeletion(session)
                    }
#endif
                }
            }
            .alignedRows()
            .navigationDestination(item: $openProfileID) { ProfileView(profileID: $0) }
#if os(tvOS)
            .mainTitle("Profile")
#else
            .screenTitle("Profile")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("profileDoneButton")
                }
            }
#endif
            .onAppear {
                let preferences = preferencesStore.load()
                autoplaysNextEpisode = preferences.autoplaysNextEpisode
                videoQuality = preferences.videoQuality
            }
            .alert(
                "Sign out of all profiles?",
                isPresented: $isConfirmingSignOut
            ) {
                Button("Cancel", role: .cancel) {}
                Button("Sign Out", role: .destructive) {
                    appState.signOut()
                }
            } message: {
                Text(Self.signOutWarning)
            }
#if os(iOS)
            .task(id: appState.account.revision) {
                let isAllowed = await appState.invitations.isAllowed()
                canInvite = isAllowed == true
                // Without an answer, this may well be the person who looks after the library.
                isGuest = isAllowed == false
            }
#endif
            .fullScreenCover(isPresented: $isAddingProfile) {
                SignInView {
                    isAddingProfile = false
                }
                .opaqueScreen()
            }
            .onChange(of: appState.account.revision) { _, _ in
                isAddingProfile = false
            }
        }
    }

    /// The current profile opens its page. The others switch with one press, and have a button for theirs.
    @ViewBuilder
    private func profileRow(_ profile: SavedProfile) -> some View {
        if isCurrent(profile) {
            NavigationLink {
                ProfileView(profileID: profile.id)
            } label: {
                ProfileRow(profile: profile, isCurrent: true)
            }
            .accessibilityIdentifier("profile-\(profile.session.userID)")
        } else {
            HStack(spacing: Style.cardSpacing) {
                Button {
                    Task {
                        do {
                            try await appState.switchProfile(profile)
                        } catch {
                            appState.account.errorMessage = UserFacingError.message(for: error)
                        }
                    }
                } label: {
                    ProfileRow(profile: profile, isCurrent: false)
                }
                .accessibilityIdentifier("profile-\(profile.session.userID)")
                Button {
                    openProfileID = profile.id
                } label: {
                    Label("About \(profile.session.username)", systemImage: "info.circle")
                        .labelStyle(.iconOnly)
                        // In line with the arrows of the other rows.
                        .tapTarget(alignment: .trailing)
                }
                .accessibilityIdentifier("about-profile-\(profile.session.userID)")
            }
#if os(tvOS)
            .buttonStyle(RowPartStyle())
#else
            .buttonStyle(.borderless)
#endif
        }
    }

#if os(iOS)
    /// Only the person who looks after a library can delete accounts there.
    private func accountDeletion(_ session: JellyfinSession) -> some View {
        Section {
            ShareLink(
                item: "Please delete my account, \(session.username), and everything saved about me from "
                    + "\(currentProfile?.serverName ?? "your library"). If you invited me with \(ClientIdentity.applicationName), "
                    + "open Profile there, choose Invite Someone, and then my name."
            ) {
                Label("Ask to Delete My Account", systemImage: "person.crop.circle.badge.xmark")
            }
            .accessibilityIdentifier("ask-to-delete-account")
        } footer: {
            Text("The person who looks after your library can delete your account. This writes the message for you.")
                .foregroundStyle(Style.detail)
        }
    }

    private static let signOutWarning = "Everyone will need to sign in again on this device, and all downloads are removed from it."
#else
    private static let signOutWarning = "Everyone will need to sign in again on this device."
#endif

    private var currentProfile: SavedProfile? {
        guard let session = appState.account.session else { return nil }
        let identifier = SavedProfile.identifier(for: session)
        return appState.account.savedProfiles.first { $0.id == identifier }
    }

    private func isCurrent(_ profile: SavedProfile) -> Bool {
        profile.id == currentProfile?.id
    }
}

#if os(tvOS)
/// Highlights one part of a row like a list highlights a whole row. The system would only highlight the icon.
private struct RowPartStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowPart(configuration: configuration)
    }

    private struct RowPart: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: Configuration

        var body: some View {
            configuration.label
                .foregroundStyle(.primary)
                .padding(.vertical, Style.tightSpacing)
                .background {
                    if isFocused {
                        RoundedRectangle(cornerRadius: Style.cornerRadius * 2)
                            .fill(.white)
                            .padding(.horizontal, -Style.spacing)
                            .padding(.vertical, -Style.tightSpacing)
                    }
                }
                // Dark words on the white highlight.
                .environment(\.colorScheme, isFocused ? .light : .dark)
                .opacity(configuration.isPressed ? 0.8 : 1)
        }
    }
}
#endif

private struct ProfileRow: View {
    let profile: SavedProfile
    let isCurrent: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Style.tightSpacing))
            : AnyLayout(HStackLayout(spacing: Style.spacing))
        layout {
            // A label like in every other row, so the names line up.
            Label {
                VStack(alignment: .leading, spacing: 0) {
                    Text(profile.session.username)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(profile.serverName)
                        .font(.subheadline)
                        .foregroundStyle(Style.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } icon: {
                Image(systemName: isCurrent ? "person.crop.circle.fill" : "person.crop.circle")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isCurrent {
                Text("Current")
                    .foregroundStyle(Style.detail)
            }
        }
        .contentShape(Rectangle())
    }
}
