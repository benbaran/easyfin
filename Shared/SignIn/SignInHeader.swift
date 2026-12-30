import CinewispCore
import SwiftUI

struct SignInHeader: View {
    var body: some View {
        VStack(spacing: Style.tightSpacing) {
            AppMark()
            Text(ClientIdentity.applicationName)
                .font(.title.bold())
            Text("Your movies, shows, and music.")
                .foregroundStyle(Style.detail)
        }
        .multilineTextAlignment(.center)
    }
}

/// Says what went wrong above the fields that can fix it.
struct ConnectionProblem: View {
    let message: String
    let title: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Style.spacing) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: Style.tightSpacing) {
                Text(message == AccountModel.sessionExpiredMessage ? "Please sign in again" : title)
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Style.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .panel()
        .accessibilityIdentifier("connectionErrorMessage")
    }
}
