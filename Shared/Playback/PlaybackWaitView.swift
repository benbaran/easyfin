import SwiftUI

/// Says why nothing is moving, and offers a way to speed it up when there is one.
struct PlaybackWaitView: View {
#if !os(tvOS)
    @Environment(\.verticalSizeClass) private var verticalSizeClass
#endif
    let controller: PlaybackController

    var body: some View {
        layout {
#if !os(tvOS)
            // As wide as the button on the other side, so the words stay below the spinner.
            if isShort, title != nil, controller.offersLowerQuality {
                LowerQualityButton(controller: controller).hidden()
            }
#endif
            if let title {
                VStack(spacing: Style.tightSpacing) {
                    Text(title)
                        .font(.headline)
                        .accessibilityIdentifier("playback-wait")
                    if let detail {
                        Text(detail)
                            .font(isShort ? .footnote : .subheadline)
                            .foregroundStyle(Style.detail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.center)
                .accessibilityElement(children: .combine)
            }
#if !os(tvOS)
            if controller.offersLowerQuality {
                LowerQualityButton(controller: controller)
            }
#endif
        }
        .frame(maxWidth: isShort ? Style.wideWaitWidth : Style.waitWidth)
        .padding(.horizontal)
        .foregroundStyle(.white)
        // Very large text would cover the controls.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(.easeInOut(duration: 0.2), value: title)
        .onChange(of: title) { _, title in
            if let title {
                AccessibilityNotification.Announcement(title).post()
            }
        }
    }

    /// Whether the timeline is close below, as on an iPhone held sideways.
    private var isShort: Bool {
#if !os(tvOS)
        verticalSizeClass == .compact
#else
        false
#endif
    }

    private var layout: AnyLayout {
        isShort ? AnyLayout(HStackLayout(spacing: Style.spacing)) : AnyLayout(VStackLayout(spacing: Style.spacing))
    }

    private var title: String? {
        controller.shownWait?.title(isMusic: controller.isMusic)
    }

    private var detail: String? {
        controller.shownWait?.detail(isLong: controller.waiting.isLong || controller.simulation != nil)
    }
}

struct LowerQualityButton: View {
    let controller: PlaybackController
    /// As wide as the other buttons of a message.
    var fillsMessage = false

    var body: some View {
        Button {
            Task { await controller.lowerQuality() }
        } label: {
            if fillsMessage {
                Text("Lower Quality").actionLabel()
            } else {
                Text("Lower Quality")
#if !os(tvOS)
                    .frame(minHeight: Style.buttonHeight)
#endif
            }
        }
        .quietButton()
        .accessibilityHint("Uses a smaller picture for this video, which arrives sooner")
        .accessibilityIdentifier("lowerQualityButton")
    }
}
