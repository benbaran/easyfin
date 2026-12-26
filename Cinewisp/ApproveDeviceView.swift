#if os(iOS)
import SwiftUI

/// Signs in an Apple TV or another device with the code it shows, so nobody types a password there.
struct ApproveDeviceView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var code: String
    @State private var errorMessage: String?
    @State private var isApproving = false
    @State private var isApproved = false
    @FocusState private var isTyping: Bool
    private let wasScanned: Bool

    /// - Parameter code: The code from the picture someone scanned, if any.
    init(code: String? = nil) {
        _code = State(initialValue: code ?? "")
        wasScanned = code != nil
    }

    var body: some View {
        NavigationStack {
            Group {
                if isApproved {
                    ContentUnavailableView(
                        "Signed In",
                        systemImage: "checkmark.circle.fill",
                        description: Text("The other device opens your library in a moment.")
                    )
                } else {
                    form
                }
            }
            .screenTitle("Sign In Another Device")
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

    private var form: some View {
        List {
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
            }
            Section {
                Button(action: approve) {
                    if isApproving {
                        ProgressView().actionLabel(fillsRow: true)
                    } else {
                        Text("Sign In as \(username)").actionLabel(fillsRow: true)
                    }
                }
                .prominentButton()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .disabled(code.count < DeviceApproval.codeLength || isApproving)
                .accessibilityIdentifier("approveDeviceButton")
            } footer: {
                Text(wasScanned
                    ? "The device showing this code will open your library. Only continue if it's yours."
                    : "On the other device, open \(ClientIdentity.applicationName) and choose Show a Code. "
                        + "Only enter codes from your own devices.")
                    .foregroundStyle(Style.detail)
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
