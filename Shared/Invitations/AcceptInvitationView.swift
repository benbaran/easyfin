#if !os(tvOS)
import CinewispCore
import SwiftUI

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
        .keepsTyping(isWorking || !(password.text + password.repeated).isEmpty)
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
