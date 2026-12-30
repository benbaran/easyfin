import SwiftUI

/// Where the large picture at the start of a page is, so the top of the screen can match what's behind it.
@MainActor
@Observable
final class TopOfPage {
    enum Position {
        /// Nothing has moved, and the picture brings its own shade.
        case atRest
        case behindBar
        case scrolledAway
    }

    fileprivate(set) var position = Position.atRest
    /// How far down the time and the buttons reach.
    fileprivate(set) var barHeight: CGFloat = 0
}

struct TopPicture: ViewModifier {
    /// Far enough for the words on a picture to stay clear of the time.
    private nonisolated static let scrollLimit: CGFloat = 40
    private static let shadeHeight: CGFloat = 140

    @Environment(TopOfPage.self) private var top: TopOfPage?
    @State private var isBesideSidebar = false

    func body(content: Content) -> some View {
        let barHeight = top?.barHeight ?? 0
        content
            .overlay(alignment: .top) {
                if needsShade {
                    LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.shadeHeight)
                        .allowsHitTesting(false)
                }
            }
            .onGeometryChange(for: Bool.self) { $0.frame(in: .global).minX > 0 } action: { isBesideSidebar = $0 }
            .onGeometryChange(for: TopOfPage.Position.self) { picture in
                let frame = picture.frame(in: .global)
                if frame.maxY < barHeight { return .scrolledAway }
                return frame.minY > -Self.scrollLimit ? .atRest : .behindBar
            } action: { top?.position = $0 }
    }

    /// Dark enough for the system to show the time in white, whatever the picture. Next to a sidebar, the time isn't
    /// on the picture. Older systems have the frosted strip instead.
    private var needsShade: Bool {
        if #available(iOS 26.0, *) { return !isBesideSidebar }
        return false
    }
}

/// Fades from the page's color, so whatever scrolls up is gone before it reaches the time and the buttons.
struct BarShade: View {
    var color = Style.page
    /// The part from the top that nothing shows through.
    var solidPart: CGFloat = 0.75

    var body: some View {
        LinearGradient(
            stops: [.init(color: color, location: solidPart), .init(color: color.opacity(0), location: 1)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// Keeps the name and the buttons at the top readable while pictures and rows move past them.
struct ClearTopBar: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { page in
                    let height = page.safeAreaInsets.top
                    BarShade()
                        // Ends above the first row, so it doesn't show until something moves.
                        .frame(height: height)
                        .offset(y: -height)
                }
                .ignoresSafeArea(edges: .horizontal)
                .opacity(isOn ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .background(Style.page)
    }
}

/// Fades a page that starts with a large picture behind the time and the buttons, and shows its name between them
/// once the picture is gone.
struct TopFade: ViewModifier {
    let title: String?
    @State private var top = TopOfPage()

    func body(content: Content) -> some View {
        content
            .environment(top)
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { top.barHeight = $0 }
            .overlay {
                GeometryReader { page in
                    let height = page.safeAreaInsets.top
                    ZStack {
                        BarShade(color: .black.opacity(0.7), solidPart: 0.4)
                            .opacity(top.position == .behindBar ? 1 : 0)
                        BarShade()
                            .opacity(showsTitle ? 1 : 0)
                    }
                    .frame(height: height + Style.sectionSpacing)
                    .offset(y: -height)
                }
                .ignoresSafeArea(edges: .horizontal)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .toolbar {
                if let title {
                    ToolbarItem(placement: .principal) {
                        // Without anything here, the system would show the name all the time.
                        ZStack {
                            Color.clear.accessibilityHidden(true)
                            if showsTitle {
                                Text(title)
                                    .font(.headline)
                                    .lineLimit(1)
                                    .transition(.opacity)
                                    .accessibilityIdentifier("name-at-top")
                            }
                        }
                    }
                }
            }
            .animation(.easeInOut(duration: 0.2), value: top.position)
    }

    private var showsTitle: Bool { top.position == .scrolledAway }
}

/// Newer systems fade every page by themselves.
struct StatusBarShade: ViewModifier {
    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { screen in
                    let height = screen.safeAreaInsets.top
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .mask {
                            LinearGradient(
                                stops: [.init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                        .frame(height: height)
                        .offset(y: -height)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}
