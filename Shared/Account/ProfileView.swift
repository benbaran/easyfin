import CinewispCore
import SwiftUI
#if !os(tvOS)
import PhotosUI
#endif

/// One saved profile: who it is, and what can be changed about it.
struct ProfileView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var showsDetails = false
    @State private var isConfirmingRemoval = false
    @State private var errorMessage: String?
#if !os(tvOS)
    @State private var photo: PhotosPickerItem?
    @State private var isChoosingPhoto = false
    @State private var isSavingPhoto = false
#endif
    let profileID: String

    /// Read again each time, because a new address changes it.
    private var profile: SavedProfile? {
        appState.account.savedProfiles.first { $0.id == profileID }
    }

    var body: some View {
        PageList {
            if let profile {
                Section {
                    header(profile)
                        .listRowBackground(Color.clear)
                }
                Section {
#if !os(tvOS)
                    pictureChooser(profile)
#endif
                    NavigationLink {
                        ChangePasswordView(profile: profile)
                    } label: {
                        Label("Change Password", systemImage: "key")
                    }
                    .accessibilityIdentifier("change-password")
                    if let errorMessage {
                        MessageLabel(message: errorMessage)
                    }
                }
                Section {
                    Button {
                        showsDetails.toggle()
                    } label: {
                        HStack {
                            Label("Details", systemImage: "info.circle")
                            Spacer()
                            Image(systemName: showsDetails ? "chevron.up" : "chevron.down")
                                .font(.subheadline.bold())
                                .foregroundStyle(Style.detail)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityValue(showsDetails ? "Open" : "Closed")
                    .accessibilityIdentifier("profile-details")
                    if showsDetails {
                        details(profile)
                    }
                }
                Section {
                    Button(role: .removalRow) {
                        isConfirmingRemoval = true
                    } label: {
                        Label("Remove This Profile", systemImage: "person.badge.minus")
                    }
                    .accessibilityIdentifier("remove-profile")
                }
            }
        }
        .alignedRows()
        .screenTitle(profile?.session.username ?? "Profile")
        .alert("Remove \(profile?.session.username ?? "this profile")?", isPresented: $isConfirmingRemoval) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive, action: remove)
        } message: {
#if !os(tvOS)
            Text("You can add this profile again later. Its downloads are removed from this device.")
#else
            Text("You can add this profile again later.")
#endif
        }
    }

    private func header(_ profile: SavedProfile) -> some View {
        VStack(spacing: Style.captionSpacing) {
            ProfilePicture(profile: profile)
                .frame(width: Style.profilePictureSize, height: Style.profilePictureSize)
            Text(profile.serverName)
                .foregroundStyle(Style.detail)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
#if os(tvOS)
        .padding(.bottom, Style.groupSpacing)
#endif
    }

    @ViewBuilder
    private func details(_ profile: SavedProfile) -> some View {
        // With symbols like the other rows, so the names line up.
        LabeledContent {
            address(appState.account.address(of: profile))
        } label: {
            Label("Address", systemImage: "externaldrive.connected.to.line.below")
        }
        if let away = appState.account.server(of: profile)?.awayAddress {
            LabeledContent {
                address(away)
            } label: {
                Label("Away from Home", systemImage: "suitcase")
            }
        }
        NavigationLink {
            ChangeAddressView(profile: profile)
        } label: {
            Label("Change Address", systemImage: "pencil")
        }
        .accessibilityIdentifier("change-address")
    }

    private func address(_ address: URL) -> some View {
        Text(address.absoluteString)
#if !os(tvOS)
            .textSelection(.enabled)
#endif
    }

#if !os(tvOS)
    private func pictureChooser(_ profile: SavedProfile) -> some View {
        Button {
            isChoosingPhoto = true
        } label: {
            HStack {
                Label("Change Picture", systemImage: "photo")
                if isSavingPhoto {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(isSavingPhoto)
        .accessibilityIdentifier("change-picture")
        .photosPicker(isPresented: $isChoosingPhoto, selection: $photo, matching: .images, preferredItemEncoding: .compatible)
        .onChange(of: photo) { _, chosen in
            guard let chosen else { return }
            save(chosen, for: profile)
        }
    }

    private func save(_ chosen: PhotosPickerItem, for profile: SavedProfile) {
        isSavingPhoto = true
        errorMessage = nil
        Task {
            defer {
                isSavingPhoto = false
                // So the same photo can be chosen again after a problem.
                photo = nil
            }
            do {
                guard let data = try await chosen.loadTransferable(type: Data.self) else {
                    throw ProfileChangeError.unreadablePicture
                }
                try await appState.account.setPicture(data, of: profile)
            } catch {
                errorMessage = appState.account.handleFailure(error, changing: profile)
            }
        }
    }
#endif

    private func remove() {
        guard let profile else { return }
        do {
            try appState.removeProfile(profile)
            dismiss()
        } catch {
            errorMessage = UserFacingError.message(for: error)
        }
    }
}

private struct ChangePasswordView: View {
    @Environment(AppState.self) private var appState
    @State private var current = ""
    @State private var new = NewPassword()
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var isDone = false
    @FocusState private var focus: Field?
    let profile: SavedProfile

    private enum Field {
        case current, new, repeated
    }

    var body: some View {
        PageList {
            if isDone {
                Section {
                    Label("Your password is changed", systemImage: "checkmark.circle.fill")
                } footer: {
                    Text("Use it the next time you sign in as \(profile.session.username) on another device.")
                        .foregroundStyle(Style.detail)
                }
            } else {
                Section {
                    SecureField("Current password", text: $current)
                        .textContentType(.password)
                        .focused($focus, equals: .current)
                        .submitLabel(.next)
                        .onSubmit { focus = .new }
                        .accessibilityIdentifier("current-password-field")
                    SecureField("New password", text: $new.text)
                        .textContentType(.newPassword)
                        .focused($focus, equals: .new)
                        .submitLabel(.next)
                        .onSubmit { focus = .repeated }
                        .accessibilityIdentifier("new-password-field")
                    SecureField("New password again", text: $new.repeated)
                        .textContentType(.newPassword)
                        .focused($focus, equals: .repeated)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .accessibilityIdentifier("repeat-password-field")
                    if let errorMessage {
                        MessageLabel(message: errorMessage)
                    }
                } footer: {
                    Text("Use at least \(NewPassword.minimumLength) characters. If you don't have a password yet, "
                        + "leave the first line empty. Your other devices will need the new password.")
                        .foregroundStyle(Style.detail)
                }
                Section {
                    FormButton("Change Password", isWorking: isSaving, action: save)
                        .disabled(!new.isFilledIn || isSaving)
                        .accessibilityIdentifier("save-password")
                }
            }
        }
        .alignedRows()
        .screenTitle("Change Password")
        .keepsTyping(!isDone && !(current + new.text + new.repeated).isEmpty)
    }

    private func save() {
        guard !isSaving, new.isFilledIn else { return }
        if let problem = new.problem {
            errorMessage = problem.rawValue
            focus = problem == .tooShort ? .new : .repeated
            return
        }
        isSaving = true
        errorMessage = nil
        focus = nil
        Task {
            defer { isSaving = false }
            do {
                try await appState.account.changePassword(of: profile, from: current, to: new.text)
                isDone = true
            } catch {
                errorMessage = appState.account.handleFailure(error, changing: profile)
            }
        }
    }
}

private struct ChangeAddressView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let profile: SavedProfile

    var body: some View {
        PageList {
            AddressForm(
                hint: "Only needed if your library moved and \(ClientIdentity.applicationName) can't find it. "
                    + "This also changes it for everyone else here who uses \(profile.serverName).",
                identifier: "new-address"
            ) { address in
                try await appState.setAddress(address, for: profile)
                dismiss()
            }
        }
        .alignedRows()
        .screenTitle("Change Address")
    }
}

/// Asks for a library's address and checks it before saving.
struct AddressForm: View {
    @State private var address = ""
    @State private var errorMessage: String?
    @State private var isSaving = false
    let hint: String
    let identifier: String
    let action: (String) async throws -> Void

    var body: some View {
        Section {
            TextField("Library address", text: $address)
                .textContentType(.URL)
#if os(iOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
#endif
                .onSubmit(save)
                .keepsTyping(!address.isEmpty)
                .accessibilityIdentifier("\(identifier)-field")
            if let errorMessage {
                MessageLabel(message: errorMessage)
            }
        } footer: {
            Text(hint).foregroundStyle(Style.detail)
        }
        Section {
            FormButton("Save", isWorking: isSaving, action: save)
                .disabled(address.isEmpty || isSaving)
                .accessibilityIdentifier("\(identifier)-save")
        }
    }

    private func save() {
        guard !isSaving, !address.isEmpty else { return }
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                try await action(address)
            } catch let error as AwayAddressError {
                errorMessage = error.errorDescription
            } catch let error as ProfileChangeError {
                errorMessage = error.errorDescription
            } catch {
                guard !UserFacingError.isCancellation(error) else { return }
                errorMessage = UserFacingError.message(for: error)
            }
        }
    }
}
