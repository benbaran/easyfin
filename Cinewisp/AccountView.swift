import SwiftUI

struct AccountView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingSignOut = false
    @State private var isConfirmingProfileRemoval = false
    @State private var isAddingProfile = false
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
                    }
                }

                Section {
                    Button {
                        isAddingProfile = true
                    } label: {
                        Label("Add Another Profile", systemImage: "person.badge.plus")
                    }
                    .accessibilityIdentifier("add-profile")

                    if appState.account.session != nil {
                        Button("Remove This Profile", role: .destructive) {
                            isConfirmingProfileRemoval = true
                        }
                    }
                }

                if let session = appState.account.session {
                    Section(titled: "Current Profile") {
                        if appState.account.server != nil {
                            NavigationLink {
                                AwayAddressView()
                            } label: {
                                Label("Watch Away From Home", systemImage: "house.and.flag")
                            }
                            .accessibilityIdentifier("away-address")
                        }
                        Button("Details") {
                            showsProfileDetails.toggle()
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
                    }
                }

                Section {
                    Toggle("Play Next Episode Automatically", isOn: $autoplaysNextEpisode)
                        .accessibilityIdentifier("autoplay-toggle")
                        .onChange(of: autoplaysNextEpisode) { _, isOn in
                            preferencesStore.update { $0.autoplaysNextEpisode = isOn }
                        }
                    Picker("Video Quality", selection: $videoQuality) {
                        ForEach(VideoQuality.allCases) { quality in
                            Text(quality.title).tag(quality)
                        }
                    }
                    .accessibilityIdentifier("video-quality-picker")
                    .onChange(of: videoQuality) { _, quality in
                        preferencesStore.update { $0.videoQuality = quality }
                    }
                } header: {
                    Text("Watching").foregroundStyle(Style.detail)
                } footer: {
                    Text("Video Quality: \(videoQuality.explanation)").foregroundStyle(Style.detail)
                }

                Section {
                    Button("Sign Out of All Profiles", role: .destructive) {
                        isConfirmingSignOut = true
                    }
                }

                Section {
                    HelpAndPrivacyButton()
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
            .confirmationDialog(
                "Sign out of all profiles?",
                isPresented: $isConfirmingSignOut
            ) {
                Button("Sign Out of All", role: .destructive) {
                    appState.account.signOut()
                }
            }
            .confirmationDialog(
                "Remove \(appState.account.session?.username ?? "this profile")?",
                isPresented: $isConfirmingProfileRemoval
            ) {
                Button("Remove Profile", role: .destructive) {
                    guard let profile = currentProfile else { return }
                    do {
                        try appState.removeProfile(profile)
                    } catch {
                        appState.account.errorMessage = UserFacingError.message(for: error)
                    }
                }
            }
            .fullScreenCover(isPresented: $isAddingProfile) {
                SignInView {
                    isAddingProfile = false
                }
            }
            .onChange(of: appState.account.revision) { _, _ in
                isAddingProfile = false
            }
        }
    }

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
