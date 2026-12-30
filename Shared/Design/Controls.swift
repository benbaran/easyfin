import SwiftUI

/// The main button below the fields of a form.
struct FormButton: View {
    let title: String
    let isWorking: Bool
    let action: () -> Void

    init(_ title: String, isWorking: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isWorking = isWorking
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            if isWorking {
                ProgressView().actionLabel(fillsRow: true)
            } else {
                Text(title).actionLabel(fillsRow: true)
            }
        }
#if !os(tvOS)
        .prominentButton()
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
#endif
    }
}

#if !os(tvOS)
/// A style instead of a modifier, so it knows about a button that's turned off before it gets its style too.
struct ProminentButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ProminentButton(configuration: configuration)
    }

    private struct ProminentButton: View {
        @Environment(\.isEnabled) private var isEnabled
#if os(macOS)
        @Environment(\.appearsActive) private var appearsActive
#endif
        let configuration: Configuration

        var body: some View {
#if os(macOS)
            // A Mac only takes the color of the words from the words themselves, and grays the button in a window
            // that's behind another one.
            Button(role: configuration.role, action: configuration.trigger) {
                configuration.label
                    .foregroundStyle(!isEnabled ? Style.detail : appearsActive ? Style.onAccent : .primary)
            }
            .buttonStyle(.borderedProminent)
            .tint(Style.accent)
            .controlSize(.large)
#else
            Button(configuration)
                .buttonStyle(.borderedProminent)
                .tint(Style.accent)
                // White words would disappear on the pale button that can't be used yet.
                .foregroundStyle(isEnabled ? Style.onAccent : Style.detail)
#endif
        }
    }
}
#endif

extension View {
    /// The main action on a screen. Apple TV highlights it in white, like every other button there.
    @ViewBuilder
    func prominentButton() -> some View {
#if os(tvOS)
        // Pure white when highlighted, instead of the system's gray.
        buttonStyle(.bordered)
            .tint(.white)
#else
        buttonStyle(ProminentButtonStyle())
#endif
    }

    /// Any other action. It stays gray, so the main one stands out.
    @ViewBuilder
    func quietButton() -> some View {
#if os(tvOS)
        // Pure white when highlighted, instead of the system's gray.
        buttonStyle(.bordered)
            .tint(.white)
#else
        buttonStyle(.bordered)
#if os(macOS)
            .controlSize(.large)
#else
            .tint(.gray)
            .foregroundStyle(.primary)
#endif
#endif
    }

    /// Something few people need, which shouldn't look like the buttons that matter.
    @ViewBuilder
    func textButton() -> some View {
#if os(macOS)
        buttonStyle(.borderless)
#else
        self
#endif
    }

    /// The label of a full-size button.
    /// - Parameter fillsRow: Makes the button as wide as the fields above it in a list.
    func actionLabel(fillsRow: Bool = false) -> some View {
#if os(macOS)
        // Buttons on a Mac are as wide as their words, unless they stand below each other.
        frame(minWidth: fillsRow ? nil : Style.iconButtonSize * 2, maxWidth: fillsRow ? .infinity : nil, minHeight: Style.buttonHeight)
#else
        font(.headline)
            .frame(maxWidth: fillsRow ? .infinity : Style.actionWidth, minHeight: Style.buttonHeight)
#endif
    }

#if !os(tvOS)
    /// A round button that floats over a player's screen.
    func floatingControl() -> some View {
        labelStyle(.iconOnly)
            .font(.system(size: 18, weight: .semibold))
            .frame(width: Style.iconButtonSize, height: Style.iconButtonSize)
            .background(.regularMaterial, in: Circle())
            .contentShape([.interaction, .accessibility], Circle())
    }

    /// A plain white control over a darkened video.
    @ViewBuilder
    func playerControl(showsName: Bool = false) -> some View {
        if showsName {
            labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.semibold))
                .fixedSize()
                .padding(.horizontal, Style.tightSpacing)
                .tapTarget()
        } else {
            labelStyle(.iconOnly)
                .font(.system(size: 20, weight: .semibold))
                .tapTarget()
        }
    }

    /// Play, pause, and skip in the middle of the video.
    func playerMainControl(isLarge: Bool = false) -> some View {
        labelStyle(.iconOnly)
            .font(.system(size: isLarge ? 44 : 30, weight: .semibold))
            .frame(width: Style.playButtonSize, height: Style.playButtonSize)
            .contentShape([.interaction, .accessibility], Circle())
    }
#endif

    /// Makes a small label easy to tap without making it look bigger.
    func tapTarget(alignment: Alignment = .center) -> some View {
#if !os(tvOS)
        frame(minWidth: Style.iconButtonSize, minHeight: Style.iconButtonSize, alignment: alignment)
            .contentShape([.interaction, .accessibility], Rectangle())
#else
        self
#endif
    }

    /// A box to type in, as tall as the buttons around it.
    @ViewBuilder
    func inputField() -> some View {
#if os(iOS)
        textFieldStyle(.plain)
            .padding(.horizontal, Style.spacing)
            .frame(minHeight: Style.iconButtonSize)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Style.cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Style.cornerRadius)
                    .strokeBorder(Color(.systemGray))
                    .allowsHitTesting(false)
            }
#elseif os(macOS)
        textFieldStyle(.roundedBorder)
            .controlSize(.large)
#else
        self
#endif
    }

    /// A box that groups a few related controls.
    func panel() -> some View {
#if os(tvOS)
        let fill = Material.thinMaterial
#else
        // Solid, because the system fades buttons that can't be used yet almost completely on glass.
        let fill = Style.row
#endif
        return padding(Style.panelPadding)
            .frame(maxWidth: Style.readableWidth)
            .background(fill, in: RoundedRectangle(cornerRadius: Style.cornerRadius * 1.6))
    }
}
