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
        ScrollView {
            VStack(spacing: 24) {
                Text("Help & Privacy")
                    .font(.largeTitle.bold())
                Text("Find answers or learn how \(ClientIdentity.applicationName) handles your information.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
#if os(tvOS)
                Text("Scan a code with your phone or tablet.")
                    .multilineTextAlignment(.center)
                HStack(alignment: .top, spacing: 80) {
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
                        VStack(spacing: 4) {
                            Text(resource.title).bold()
                            Text(resource.address)
                                .accessibilityIdentifier("helpAddress-\(resource)")
                        }
                    }
                }
#else
                ForEach(HelpResource.allCases, id: \.self) { resource in
                    Button(resource.title) {
                        guard let url = URL(string: resource.address) else {
                            showingOpenError = true
                            return
                        }
                        openURL(url) { accepted in
                            if !accepted {
                                showingOpenError = true
                            }
                        }
                    }
                    .accessibilityIdentifier("helpLink-\(resource)")
                }
#endif
                Button("Done") {
                    dismiss()
                }
                .accessibilityIdentifier("helpDoneButton")
            }
            .padding(32)
            .frame(maxWidth: .infinity)
        }
#if os(iOS)
        .alert("Couldn't open the page", isPresented: $showingOpenError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please check your connection and try again.")
        }
#endif
    }

#if os(tvOS)
    private func code(for resource: HelpResource) -> some View {
        VStack(spacing: 12) {
            Text(resource.title)
                .font(.title2.bold())
            if let image = qrCode(for: resource.address) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 260, height: 260)
                    .padding(16)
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
