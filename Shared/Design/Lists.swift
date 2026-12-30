import SwiftUI

/// A list in the colors of every other page. The system's own would turn the page gray and the rows white.
struct PageList<Rows: View>: View {
    /// On a Mac, movies and songs fill the page, while choices look like the ones in System Settings.
    var showsTitles = false
    @ViewBuilder let rows: Rows

    var body: some View {
#if os(tvOS)
        List { rows }
#elseif os(macOS)
        if showsTitles {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Style.tightSpacing) { rows }
                    .buttonStyle(RowButtonStyle())
                    .padding(.horizontal, Style.margin)
                    .padding(.vertical, Style.topSpacing)
            }
        } else {
            Form {
                Group { rows }
                    .buttonStyle(RowButtonStyle())
            }
            .formStyle(.grouped)
        }
#else
        List {
            Group { rows }
                .listRowBackground(Style.row)
                // On a Mac, icons in a list ignore the app's color and turn blue.
                .listItemTint(Style.accent)
        }
        .scrollContentBackground(.hidden)
#endif
    }
}

extension Section where Parent == ListHeading, Content: View, Footer == EmptyView {
    /// A group in a list, with a heading that's easy to read.
    init(titled title: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) {
            ListHeading(title: title)
        }
    }
}

/// The heading above a group in a list.
struct ListHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .foregroundStyle(Style.detail)
#if os(tvOS)
            .font(.callout)
            .padding(.top, Style.groupSpacing)
            .padding(.bottom, Style.tightSpacing * 2)
#endif
    }
}

/// Something to do with a whole list.
struct ListAction: Identifiable {
    let title: String
    let systemImage: String
    let id: String
    let perform: () -> Void

    init(_ title: String, systemImage: String, identifier: String, perform: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        id = identifier
        self.perform = perform
    }
}

#if !os(tvOS)
struct ButtonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Style.tightSpacing * 2) {
            configuration.icon
            configuration.title
        }
    }
}
#endif

/// The buttons above a list, with the main one first. Apple TV shows them as rows, which are easier to reach there.
struct ListActions: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let actions: [ListAction]

    var body: some View {
#if os(macOS)
        HStack(spacing: Style.rowSpacing) { buttons }
            .padding(.vertical, Style.tightSpacing)
#else
        rows
#endif
    }

#if !os(macOS)
    private var rows: some View {
        Section {
#if os(tvOS)
            ForEach(actions) { action in
                Button(action: action.perform) {
                    Label(action.title, systemImage: action.systemImage)
                }
                .accessibilityIdentifier(action.id)
            }
#else
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: Style.rowSpacing))
                : AnyLayout(HStackLayout(spacing: Style.rowSpacing))
            layout { buttons }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
#endif
        }
    }
#endif

#if !os(tvOS)
    private var buttons: some View {
        ForEach(actions) { action in
            if action.id == actions.first?.id {
                button(action).prominentButton()
            } else {
                button(action).quietButton()
            }
        }
    }

    private func button(_ action: ListAction) -> some View {
        Button(action: action.perform) {
            Label(action.title, systemImage: action.systemImage)
                // A list would leave more room after the symbol than other buttons do.
                .labelStyle(ButtonLabelStyle())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
#if os(macOS)
                .actionLabel()
#else
                .actionLabel(fillsRow: true)
#endif
        }
        .accessibilityIdentifier(action.id)
    }
#endif
}

/// A row with a symbol, a name, and more about it below.
struct DetailedLabel: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    let detail: String
    let systemImage: String

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // A list would wrap very large words around the symbol and cut off the second line.
            HStack(alignment: .firstTextBaseline, spacing: Style.spacing) {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
                words
            }
        } else {
            Label { words } icon: { Image(systemName: systemImage) }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .foregroundStyle(.primary)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Style.detail)
                // The names of subtitles can be very long.
                .lineLimit(2)
        }
        // A button would otherwise center them.
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension Optional where Wrapped == ButtonRole {
    /// Removes something from a row in a list. Red is too faint on Apple TV's white highlighted row.
    static var removalRow: ButtonRole? {
#if os(tvOS)
        nil
#else
        .destructive
#endif
    }
}

extension View {
    /// Lines up the icons and names in a list, and keeps its rows a comfortable width. Apple TV otherwise lets
    /// wide icons touch the name and hides white icons on the highlighted row.
    @ViewBuilder
    func alignedRows() -> some View {
#if os(tvOS)
        labelStyle(RowLabelStyle())
            // Keeps the highlighted first row clear of the screen's title.
            .contentMargins(.top, Style.groupSpacing, for: .scrollContent)
            .frame(maxWidth: Style.listWidth)
            .frame(maxWidth: .infinity)
            .preference(key: CenteredRowsKey.self, value: true)
#elseif os(macOS)
        self
#else
        contentMargins(.top, Style.topSpacing, for: .scrollContent)
            .listSectionSpacing(Style.groupSpacing)
            .modifier(ReadableRows())
#endif
    }
}
