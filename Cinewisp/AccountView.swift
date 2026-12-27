import SwiftUI

struct AccountView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingSignOut = false
    @State private var isConfirmingProfileRemoval = false
    @State private var isAddingProfile = false
#if os(iOS)
    @State private var isApprovingDevice = false
    @State private var canInvite = false
    /// Whether someone else looks after the library, and so after this person's account.
    @State private var isGuest = false
#endif
    @State private var showsProfileDetails = false
    @State private var autoplaysNextEpisode = true
    @State private var videoQuality: VideoQuality = .automatic
    private let preferencesStore = PlaybackPreferencesStore()

    var body: some View {
        NavigationStack {
            List {
                if let message = appState.account.errorMessage {
                    Section(titled: "Notice") {
                        MessageLabel(message: message)
                    }
                }

                if !appState.account.savedProfiles.isEmpty {
                    Section(titled: "Profiles") {
                        ForEach(appState.account.savedProfiles) { profile in
                            Button {
                                guard !isCurrent(profile) else { return }
                                Task {
                                    do {
                                        try await appState.switchProfile(profile)
                                    } catch {
                                        appState.account.errorMessage = UserFacingError.message(for: error)
                                    }
                                }
                            } label: {
                                ProfileRow(profile: profile, isCurrent: isCurrent(profile))
                            }
                            .buttonStyle(ProfileRowStyle())
                            .accessibilityIdentifier("profile-\(profile.session.userID)")
                            .disabled(isCurrent(profile))
                        }
                        Button {
                            isAddingProfile = true
                        } label: {
                            Label("Add Another Profile", systemImage: "person.badge.plus")
                        }
                        .accessibilityIdentifier("add-profile")
#if os(iOS)
                        if appState.account.session != nil {
                            Button {
                                isApprovingDevice = true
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
                            Label("Watch Away From Home", systemImage: "house.and.flag")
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
                        Button {
                            showsProfileDetails.toggle()
                        } label: {
                            Label("Details", systemImage: "info.circle")
                        }
                        if showsProfileDetails {
                            LabeledContent("Name", value: session.username)
                            LabeledContent("Server") {
                                Text(session.address.absoluteString)
#if os(iOS)
                                    .textSelection(.enabled)
#endif
                            }
                        }
                        Button(role: .removalRow) {
                            isConfirmingProfileRemoval = true
                        } label: {
                            Label("Remove This Profile", systemImage: "person.badge.minus")
                        }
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
            .alert(
                "Remove \(appState.account.session?.username ?? "this profile")?",
                isPresented: $isConfirmingProfileRemoval
            ) {
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) {
                    guard let profile = currentProfile else { return }
                    do {
                        try appState.removeProfile(profile)
                    } catch {
                        appState.account.errorMessage = UserFacingError.message(for: error)
                    }
                }
            } message: {
                Text(Self.removalWarning)
            }
#if os(iOS)
            .popup(isPresented: $isApprovingDevice) { ApproveDeviceView() }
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
    private static let removalWarning = "You can add this profile again later. Its downloads are removed from this device."
#else
    private static let signOutWarning = "Everyone will need to sign in again on this device."
    private static let removalWarning = "You can add this profile again later."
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

/// Keeps the current profile easy to read, though there's nothing to choose.
private struct ProfileRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

private struct ProfileRow: View {
    let profile: SavedProfile
    let isCurrent: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        let layout = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Style.tightSpacing))
            : AnyLayout(HStackLayout(spacing: Style.spacing))
        layout {
            Image(systemName: "person.crop.circle.fill")
                .font(.title)
                .foregroundStyle(isCurrent ? Style.accent : Style.detail)

            VStack(alignment: .leading, spacing: 0) {
                Text(profile.session.username)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(profile.serverName)
                    .font(.subheadline)
                    .foregroundStyle(Style.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isCurrent {
                Label("Current", systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .labelStyle(.titleAndIcon)
#if os(iOS)
                    .foregroundStyle(Style.accent)
#endif
            } else if !isLargeText {
                Image(systemName: "chevron.forward")
                    .foregroundStyle(Style.detail)
            }
        }
        .frame(minHeight: Style.iconButtonSize)
        .contentShape(Rectangle())
    }
}
