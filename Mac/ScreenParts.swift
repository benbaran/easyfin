import SwiftUI

struct ShortPopupKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

struct PopupSize: ViewModifier {
    @State private var isShort = false

    func body(content: Content) -> some View {
        content
            .frame(minWidth: Style.popupWidth, minHeight: isShort ? Style.shortPopupHeight : Style.popupHeight)
            .onPreferenceChange(ShortPopupKey.self) { [$isShort] in $isShort.wrappedValue = $0 }
    }
}

/// A row that does something, highlighted under the pointer. A Mac would draw a small button inside the row.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        @Environment(\.isEnabled) private var isEnabled
        @State private var isPointedAt = false
        let configuration: Configuration

        var body: some View {
            configuration.label
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity, minHeight: Style.buttonHeight, alignment: .leading)
                .contentShape(Rectangle())
                .background {
                    RoundedRectangle(cornerRadius: Style.cornerRadius / 2)
                        .fill(.quaternary)
                        .opacity(isEnabled && (isPointedAt || configuration.isPressed) ? 1 : 0)
                        .padding(.horizontal, -Style.tightSpacing)
                }
                .onHover { isPointedAt = $0 }
        }

        private var foreground: Color {
            if !isEnabled { return Style.detail }
            return configuration.role == .destructive ? .red : .primary
        }
    }
}

/// Arrows at both ends of a row while the pointer is on it. Many mice can't scroll sideways.
struct SidewaysArrows: ViewModifier {
    private struct Reach: Equatable {
        var offset: CGFloat = 0
        var width: CGFloat = 0
        var end: CGFloat = 0
    }

    @State private var position = ScrollPosition(edge: .leading)
    @State private var reach = Reach()
    @State private var isPointedAt = false

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: Reach.self) { geometry in
                Reach(
                    offset: geometry.contentOffset.x + geometry.contentInsets.leading,
                    width: geometry.containerSize.width,
                    // The container's width already leaves out the margins.
                    end: geometry.contentSize.width - geometry.containerSize.width
                )
            } action: { _, new in reach = new }
            .overlay(alignment: .leading) {
                if isPointedAt, reach.offset > 1 {
                    arrow("Previous", systemImage: "chevron.backward", by: -1)
                }
            }
            .overlay(alignment: .trailing) {
                if isPointedAt, reach.offset < reach.end - 1 {
                    arrow("Next", systemImage: "chevron.forward", by: 1)
                }
            }
            .onHover { isPointedAt = $0 }
    }

    private func arrow(_ title: String, systemImage: String, by direction: CGFloat) -> some View {
        Button {
            // A part of what's visible stays, so nobody loses their place.
            let target = min(max(reach.offset + direction * reach.width * 0.8, 0), reach.end)
            withAnimation { position.scrollTo(x: target) }
        } label: {
            Label(title, systemImage: systemImage)
                .floatingControl()
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Style.tightSpacing)
    }
}

/// A row that continues on the next line when it reaches the edge.
struct WrappingRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, within: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, place) in zip(subviews, arrange(subviews, within: bounds.width).places) {
            subview.place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, within width: CGFloat) -> (places: [CGPoint], size: CGSize) {
        var places: [CGPoint] = []
        var next = CGPoint.zero
        var size = CGSize.zero
        for subview in subviews {
            let needed = subview.sizeThatFits(.unspecified)
            if next.x > 0, next.x + needed.width > width {
                next = CGPoint(x: 0, y: size.height + spacing)
            }
            places.append(next)
            size = CGSize(width: max(size.width, next.x + needed.width), height: max(size.height, next.y + needed.height))
            next.x += needed.width + spacing
        }
        return (places, size)
    }
}

extension View {
    func sidewaysArrows() -> some View {
        modifier(SidewaysArrows())
    }
}

/// Fills the width, and is never taller than a whole wide picture, so a narrow window doesn't lose its sides.
struct PictureHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let tallest = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: min(tallest, max(width * 9 / 16, Style.shortestHero)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(bounds.size))
        }
    }
}

/// A page that iPhone opens from a list, in a window of its own size with a button to close it.
struct PageInSheet<Content: View>: View {
    @Environment(AppState.self) private var appState
    @ViewBuilder let content: Content
    let close: () -> Void

    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
                }
        }
        .environment(appState)
        .popupSize()
    }
}
