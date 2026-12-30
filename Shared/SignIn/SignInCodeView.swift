#if os(tvOS)
import CoreImage.CIFilterBuiltins
#endif
import CinewispCore
import SwiftUI

/// The code that someone types on a device that's already signed in.
struct SignInCodeView: View {
    let code: String
    let cancelTitle: String
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: Style.rowSpacing) {
#if os(tvOS)
            HStack(spacing: Style.cardSpacing) {
                if let link = DeviceApproval.link(code: code) {
                    ScannablePicture(link: link)
                }
                VStack(alignment: .leading, spacing: Style.rowSpacing) {
                    Text("Scan with your iPhone or iPad")
                        .font(.headline)
                    Text(code)
                        .font(.largeTitle.bold())
                        .monospaced()
                    Text("Or type the code in \(ClientIdentity.applicationName) there: Profile, then Sign In Another Device.")
                        .foregroundStyle(Style.detail)
                }
            }
            Text("No iPhone or iPad? Sign in to your library in a web browser and open Quick Connect.")
                .font(.footnote)
                .foregroundStyle(Style.detail)
                .multilineTextAlignment(.center)
#else
            Text("Enter this code on another device")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(code)
                .font(.largeTitle.bold())
                .monospaced()
                .textSelection(.enabled)
            Text("In \(ClientIdentity.applicationName) on a device that's signed in, go to Profile and choose "
                + "Sign In Another Device. In a web browser, sign in to your library and open Quick Connect.")
                .multilineTextAlignment(.center)
                .foregroundStyle(Style.detail)
#endif
            HStack(spacing: Style.spacing) {
                ProgressView()
                Text("Waiting for approval…")
                    .foregroundStyle(Style.detail)
            }
            .accessibilityElement(children: .combine)
            Button(cancelTitle, role: .cancel) {
                onCancel()
            }
            .quietButton()
        }
        .panel()
    }
}

#if os(tvOS)
/// A link that a phone's camera can open.
private struct ScannablePicture: View {
    let link: URL

    var body: some View {
        if let picture {
            Image(decorative: picture, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: Style.scannableSize, height: Style.scannableSize)
                .padding(Style.spacing)
                // Cameras need a light border around it.
                .background(.white, in: RoundedRectangle(cornerRadius: Style.cornerRadius))
        }
    }

    private var picture: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(link.absoluteString.utf8)
        return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}
#endif
