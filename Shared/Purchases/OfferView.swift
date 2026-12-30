import CinewispCore
import SwiftUI

/// Explains the free trial before it starts, and offers the app once it's over.
struct OfferView: View {
    @Environment(AppState.self) private var appState

    private var purchases: PurchasesModel { appState.purchases }

    var body: some View {
        // One layout for every length. Swapping it when a message appears would drop Apple TV's highlight.
        GeometryReader { screen in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: screen.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .opaqueScreen()
#if os(tvOS)
        .onExitCommand { appState.nowPlaying.closeOffer() }
#endif
        .task { await purchases.loadPrices() }
        // Someone may approve the purchase while this is open.
        .onChange(of: purchases.access == .bought) { _, isBought in
            if isBought { appState.nowPlaying.continueAfterOffer() }
        }
    }

    private var content: some View {
        VStack(spacing: Style.groupSpacing) {
            AppMark()
            Text(title)
#if os(tvOS)
                // Fits on one line.
                .font(.title3.bold())
#else
                .font(.title2.bold())
#endif
                .accessibilityAddTraits(.isHeader)
            Text(explanation)
                .foregroundStyle(Style.detail)
            if let message = purchases.errorMessage {
                MessageLabel(message: message)
            }
            buttons
                .disabled(purchases.isWorking)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: Style.readableWidth)
        .padding(Style.panelPadding)
    }

    private var buttons: some View {
        VStack(spacing: Style.rowSpacing) {
            if purchases.access == .notStarted {
                action("Start Free Trial", identifier: "startTrialButton") { await purchases.buy(.trial) }
                    .prominentButton()
            } else {
                BuyButton { appState.nowPlaying.continueAfterOffer() }
                    .prominentButton()
            }
            Button {
                appState.nowPlaying.closeOffer()
            } label: {
                Text("Not Now").actionLabel()
            }
            .quietButton()
#if os(macOS)
            .keyboardShortcut(.cancelAction)
#endif
            .accessibilityIdentifier("closeOfferButton")
            // Few people need this one, so it stays small.
            Button {
                Task {
                    if await purchases.restore() { appState.nowPlaying.continueAfterOffer() }
                }
            } label: {
                Text("Restore My Purchase").tapTarget()
            }
            .textButton()
            .accessibilityIdentifier("restorePurchaseButton")
        }
        .padding(.top, Style.spacing)
    }

    private func action(_ title: String, identifier: String, _ perform: @escaping () async -> Bool) -> some View {
        Button {
            Task {
                if await perform() { appState.nowPlaying.continueAfterOffer() }
            }
        } label: {
            Text(title).actionLabel()
        }
        .accessibilityIdentifier(identifier)
    }

    private var title: String {
        switch purchases.access {
        case .notStarted: "Try \(ClientIdentity.applicationName) free for \(AppAccess.trialDays) days"
        case .trial(let daysLeft): TrialText.remaining(daysLeft)
        case .ended: "Your free trial is over"
        case .bought: "Thank you"
        }
    }

    private var explanation: String {
        let cost = purchases.price.map { "for \($0)" } ?? "with one purchase"
        return switch purchases.access {
        case .notStarted:
            "After that, playing movies, shows, and music stops until you buy the app \(cost). "
                + "Pay once, no subscription. You're never charged automatically."
        case .trial, .ended: "Keep watching \(cost). Pay once, no subscription, on all your devices."
        case .bought: "\(ClientIdentity.applicationName) is yours."
        }
    }
}

struct BuyButton: View {
    @Environment(AppState.self) private var appState
    var fillsRow = false
    var onBought: () -> Void = {}

    var body: some View {
        Button {
            Task {
                if await appState.purchases.buy(.fullApp) { onBought() }
            }
        } label: {
            Text(appState.purchases.price.map { "Buy for \($0)" } ?? "Buy").actionLabel(fillsRow: fillsRow)
        }
        .accessibilityIdentifier("buyButton")
    }
}

enum TrialText {
    static func remaining(_ days: Int) -> String {
        days == 1 ? "Last day of your free trial" : "\(days) days left in your free trial"
    }
}

/// The trial and the purchase, in Profile. Gone once someone bought the app.
struct PurchaseSection: View {
    @Environment(AppState.self) private var appState

    private var purchases: PurchasesModel { appState.purchases }

    var body: some View {
        if purchases.access != .bought, purchases.isOffered {
            Section {
                Button {
                    Task { _ = await purchases.buy(.fullApp) }
                } label: {
                    Label("Buy for \(purchases.price ?? "")", systemImage: "cart")
                }
                .accessibilityIdentifier("profileBuyButton")
                Button {
                    Task { _ = await purchases.restore() }
                } label: {
                    Label("Restore My Purchase", systemImage: "arrow.clockwise")
                }
                if let message = purchases.errorMessage {
                    MessageLabel(message: message)
                }
            } header: {
                ListHeading(title: ClientIdentity.applicationName)
            } footer: {
                Text(status).foregroundStyle(Style.detail)
            }
            .disabled(purchases.isWorking)
            .onAppear { purchases.clearError() }
        }
    }

    private var status: String {
        switch purchases.access {
        case .notStarted: "Free for \(AppAccess.trialDays) days from the first thing you play. Pay once, no subscription."
        case .trial(let daysLeft): "\(TrialText.remaining(daysLeft)). Pay once, no subscription."
        case .ended: "Your free trial is over. Pay once, no subscription."
        case .bought: ""
        }
    }
}
