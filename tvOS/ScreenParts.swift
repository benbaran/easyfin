import SwiftUI

/// Tells a page that its rows sit in the middle of the screen.
struct CenteredRowsKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// The system's own title is too faint to read on Apple TV, and stays in place while covers move past it.
/// This one lines up with what's below it: covers start on the left, and lists sit in the middle.
struct TVScreenTitle<Button: View>: ViewModifier {
    let title: String
    let showsButton: Bool
    let button: Button
    @State private var isScrolled = false
    @State private var hasCenteredRows = false

    func body(content: Content) -> some View {
        trackingScroll(content)
            .onPreferenceChange(CenteredRowsKey.self) { hasCenteredRows = $0 }
            .overlay {
                // The system makes a name on the left of its own bar look like a button, and menus there don't open.
                GeometryReader { page in
                    ZStack {
                        name
                            .frame(maxWidth: .infinity, alignment: hasCenteredRows ? .center : .leading)
                        if showsButton, !isScrolled {
                            button
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    .frame(width: page.size.width, height: Style.titleRowHeight)
                    // Reaches the button from any cover below it.
                    .focusSection()
                    .offset(y: -Style.titleRowHeight)
                }
            }
            .toolbar {
                // Keeps the room for the name.
                ToolbarItem(placement: .principal) { name.hidden() }
            }
            .animation(.default, value: isScrolled)
    }

    private var name: some View {
        Text(title)
            .font(.title3.bold())
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
            .opacity(isScrolled ? 0 : 1)
    }

    @ViewBuilder
    private func trackingScroll(_ content: Content) -> some View {
        if #available(tvOS 18.0, *) {
            content.onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > Style.sectionSpacing
            } action: { _, isScrolled in
                self.isScrolled = isScrolled
            }
        } else {
            content
        }
    }
}

struct HighlightClearance: ViewModifier {
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content
            .offset(y: isFocused ? Style.highlightedCaptionShift : 0)
            .animation(.easeOut(duration: 0.2), value: isFocused)
    }
}

struct RowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Style.rowSpacing) {
            configuration.icon
                .foregroundStyle(.primary)
                .frame(width: Style.thumbnailSize)
            configuration.title
        }
    }
}
