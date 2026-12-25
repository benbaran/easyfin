import SwiftUI
#if os(tvOS)
import CoreImage.CIFilterBuiltins
import UIKit
#endif

private enum HelpResource: CaseIterable {
    case support
    case privacy

    var title: String {
        switch self {
        case .support: "Get Help"
        case .privacy: "Privacy Policy"
        }
    }

    var address: String {
        switch self {
        case .support: "https://benbaran.github.io/easyfin/#support"
        case .privacy: "https://benbaran.github.io/easyfin/privacy.html"
        }
    }
}

struct HelpAndPrivacyButton: View {
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Label("Help & Privacy", systemImage: "questionmark.circle")
                .tapTarget()
        }
        .accessibilityIdentifier("helpAndPrivacyButton")
        .sheet(isPresented: $isPresented) {
            HelpAndPrivacyView()
        }
    }
}

private struct HelpAndPrivacyView: View {
    @Environment(\.dismiss) private var dismiss
#if os(iOS)
    @Environment(\.openURL) private var openURL
    @State private var showingOpenError = false
#else
    @State private var showingDetails = false
#endif

    var body: some View {
#if os(iOS)
        NavigationStack {
            List {
                Section {
                    ForEach(HelpResource.allCases, id: \.self) { resource in
                        resourceButton(resource)
                    }
                } header: {
                    Text("Find answers or learn how \(ClientIdentity.applicationName) handles your information.")
                        .textCase(nil)
                }
            }
            .alignedRows()
            .screenTitle("Help & Privacy")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close Help & Privacy")
                    .accessibilityIdentifier("helpDoneButton")
                }
            }
        }
        .alert("Couldn't open the page", isPresented: $showingOpenError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please check your connection and try again.")
        }
#else
        ScrollView {
            VStack(spacing: Style.sectionSpacing) {
                Text("Help & Privacy")
                    .font(.title2.bold())
                Text("Find answers or learn how \(ClientIdentity.applicationName) handles your information.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Style.detail)
                Text("Scan a code with your phone or tablet.")
                    .multilineTextAlignment(.center)
                HStack(alignment: .top, spacing: Style.sectionSpacing * 2) {
                    ForEach(HelpResource.allCases, id: \.self) { resource in
                        code(for: resource)
                    }
                }
                Button(showingDetails ? "Hide Details" : "Details") {
                    showingDetails.toggle()
                }
                .accessibilityIdentifier("helpDetailsButton")
                if showingDetails {
                    ForEach(HelpResource.allCases, id: \.self) { resource in
                        VStack(spacing: Style.tightSpacing) {
                            Text(resource.title).bold()
                            Text(resource.address)
                                .accessibilityIdentifier("helpAddress-\(resource)")
                        }
                    }
                }
                Button("Done") {
                    dismiss()
                }
                .accessibilityIdentifier("helpDoneButton")
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
#endif
    }

#if os(iOS)
    private func resourceButton(_ resource: HelpResource) -> some View {
        Button {
            guard let url = URL(string: resource.address) else {
                showingOpenError = true
                return
            }
            openURL(url) { accepted in
                if !accepted {
                    showingOpenError = true
                }
            }
        } label: {
            Label(
                resource.title,
                systemImage: resource == .support ? "questionmark.circle" : "hand.raised"
            )
            .frame(minHeight: Style.iconButtonSize)
        }
        .accessibilityIdentifier("helpLink-\(resource)")
    }
#endif

#if os(tvOS)
    private func code(for resource: HelpResource) -> some View {
        VStack(spacing: Style.spacing) {
            SectionTitle(resource.title)
            if let image = qrCode(for: resource.address) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 260, height: 260)
                    .padding(Style.panelPadding / 2)
                    .background(.white)
                    .accessibilityLabel("\(resource.title) code. Choose Details to hear the address.")
                    .accessibilityIdentifier("helpCode-\(resource)")
            } else {
                Text("Couldn't show the code. Choose Details for the address.")
                    .frame(width: 292, height: 292)
            }
        }
    }

    private func qrCode(for address: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(address.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let image = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: image)
    }
#endif
}
