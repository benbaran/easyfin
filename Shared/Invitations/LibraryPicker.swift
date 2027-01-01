#if !os(tvOS)
import CinewispCore
import SwiftUI

/// Chooses what someone can watch, with a switch for each library.
struct LibraryPicker: View {
    let libraries: [SharedLibrary]
    @Binding var access: LibraryAccess

    var body: some View {
        Section {
            ForEach(libraries) { library in
                Toggle(library.name, isOn: choice(of: library))
                    .tint(.green)
                    // Someone who can't watch anything wouldn't need an invitation.
                    .disabled(chosen == [library.id])
                    .accessibilityIdentifier("share-\(library.name)")
            }
        } footer: {
            Text(access == .everything ? "Libraries you add later are included." : "Libraries you add later aren't included.")
                .foregroundStyle(Style.detail)
        }
    }

    private var chosen: Set<String> { Set(libraries.filter(access.includes).map(\.id)) }

    private func choice(of library: SharedLibrary) -> Binding<Bool> {
        Binding {
            access.includes(library)
        } set: { isOn in
            let chosen = isOn ? chosen.union([library.id]) : chosen.subtracting([library.id])
            access = chosen.count == libraries.count ? .everything : .only(chosen)
        }
    }
}

/// Changes what someone who was invited can watch.
struct MemberAccessView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var access: LibraryAccess
    @State private var errorMessage: String?
    @State private var isWorking = false
    let member: LibraryMember

    init(member: LibraryMember) {
        self.member = member
        _access = State(initialValue: member.access ?? .everything)
    }

    var body: some View {
        PageList {
            LibraryPicker(libraries: appState.invitations.libraries, access: $access)
            Section {
                if let errorMessage {
                    MessageLabel(message: errorMessage)
                }
                FormButton("Save", isWorking: isWorking, action: save)
                    .disabled(access == member.access)
                    .accessibilityIdentifier("saveAccessButton")
            }
        }
        .alignedRows()
        .disabled(isWorking)
        .screenTitle("\(member.name) Can Watch")
    }

    private func save() {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        Task {
            defer { isWorking = false }
            do {
                try await appState.invitations.setAccess(access, of: member)
                dismiss()
            } catch {
                errorMessage = appState.handleFailure(error)
            }
        }
    }
}
#endif
