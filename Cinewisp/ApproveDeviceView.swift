#if os(iOS)
import CinewispCore
import SwiftUI

/// Asks before a scanned device signs in, over whatever is on the screen.
struct ApproveDeviceView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isApproved = false
    let code: String

    var body: some View {
        NavigationStack {
            ApproveDeviceForm(code: code) { isApproved = true }
                .toolbar {
                    if isApproved {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    } else {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { dismiss() }
                        }
                    }
                }
        }
        .shortSheet()
    }
}

/// Signs in an Apple TV or another device with the code it shows, so nobody types a password there.
struct ApproveDeviceForm: View {
    @Environment(AppState.self) private var appState
    @State private var code: String
    @State private var errorMessage: String?
    @State private var isApproving = false
    @State private var isApproved = false
    @FocusState private var isTyping: Bool
    private let wasScanned: Bool
    private let onApproved: () -> Void

    /// - Parameter code: The code from the picture someone scanned, if any.
    init(code: String? = nil, onApproved: @escaping () -> Void = {}) {
        _code = State(initialValue: code ?? "")
        wasScanned = code != nil
        self.onApproved = onApproved
    }

    var body: some View {
        Group {
            if isApproved {
                MessageView(
                    "Signed In",
                    systemImage: "checkmark.circle.fill",
                    message: "The other device opens your library in a moment."
                )
            } else {
                form
            }
        }
        .screenTitle("Sign In Another Device")
    }

    private var form: some View {
        PageList {
            Section {
                TextField("Code", text: $code)
                    .font(.title.bold())
                    .monospaced()
                    .multilineTextAlignment(.center)
                    .keyboardType(.numberPad)
                    .focused($isTyping)
                    .onChange(of: code) { _, typed in
                        code = DeviceApproval.digits(in: typed)
                        errorMessage = nil
                    }
                    .accessibilityIdentifier("deviceCodeField")
                if let errorMessage {
                    MessageLabel(message: errorMessage)
                }
            } footer: {
                Text(wasScanned
                    ? "The device showing this code will open your library. Only continue if it's yours."
                    : "On the other device, open \(ClientIdentity.applicationName) and choose Show a Code. "
                        + "Only enter codes from your own devices.")
                    .foregroundStyle(Style.detail)
            }
            Section {
                FormButton("Sign In as \(username)", isWorking: isApproving, action: approve)
                    .disabled(code.count < DeviceApproval.codeLength || isApproving)
                    .accessibilityIdentifier("approveDeviceButton")
            }
        }
        .alignedRows()
        .onAppear { isTyping = !wasScanned }
    }

    private var username: String { appState.account.session?.username ?? "You" }

    private func approve() {
        guard !isApproving else { return }
        isApproving = true
        errorMessage = nil
        Task {
            defer { isApproving = false }
            do {
                try await appState.account.approveDevice(code: code)
                isTyping = false
                isApproved = true
                onApproved()
            } catch DeviceApprovalError.unknownCode {
                errorMessage = "That code didn't work. Check it, or show a new one on the other device. "
                    + "Both devices need to use the same library."
            } catch {
                errorMessage = appState.presentableMessage(for: error)
            }
        }
    }
}
#endif
