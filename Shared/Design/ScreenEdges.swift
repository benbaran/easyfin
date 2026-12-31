import SwiftUI

extension View {
    /// Continues a large picture behind the bar at the side of a folding iPhone, instead of leaving a white strip.
    @ViewBuilder
    func continuesBehindSideBar() -> some View {
#if compiler(>=6.2)
        if #available(iOS 26.0, tvOS 26.0, macOS 26.0, *) {
            backgroundExtensionEffect()
        } else {
            self
        }
#else
        self
#endif
    }

#if os(iOS)
    /// What scrolls up fades below the title. The other choice of the system is a hard line across posters and names.
    /// Popups need their own, because they don't take over the choice of the screen behind.
    @ViewBuilder
    func fadesAtTop() -> some View {
#if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
#else
        self
#endif
    }
#endif

    /// Pictures and lists fade out below the time, the battery, and the Dynamic Island instead of running into them.
    /// Belongs on the outermost view, where the safe area is only what the device itself takes.
    @ViewBuilder
    func keepsStatusBarClear() -> some View {
#if os(iOS)
#if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            fadesAtTop()
        } else {
            modifier(StatusBarShade())
        }
#else
        modifier(StatusBarShade())
#endif
#else
        self
#endif
    }

#if os(iOS)
    /// Belongs on a page that starts with a large picture behind the buttons at the top.
    func fadesBehindTopBar() -> some View {
        modifier(TopFade(title: nil))
    }
#endif

    /// Belongs on a large picture that starts at the very top of the screen.
    @ViewBuilder
    func reachesTopOfScreen() -> some View {
#if os(iOS)
        modifier(TopPicture())
#else
        self
#endif
    }

#if !os(tvOS)
    /// A large picture that still leaves room for what's below it, also when the screen is wide and short.
    func heroHeight(_ scale: CGFloat) -> some View {
#if os(macOS)
        // Windows come in every shape, so the width decides too.
        PictureHeight {
            containerRelativeFrame(.vertical) { height, _ in max(height * 0.6, Style.shortestHero) }
        }
#else
        containerRelativeFrame(.vertical) { height, _ in
            min(Style.heroHeight * scale, max(height * 0.6, Style.shortestHero))
        }
#endif
    }
#endif

    /// Fills the window and centers what's in it, unless that's too tall. Other devices start at the top.
    @ViewBuilder
    func centeredInWindow() -> some View {
#if os(macOS)
        frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height }
#else
        self
#endif
    }

    /// Screens on Apple TV that sit on a picture are always dark, like the picture.
    @ViewBuilder
    func overScene<Scene: View>(@ViewBuilder _ scene: () -> Scene) -> some View {
#if os(tvOS)
        background { scene() }
            .environment(\.colorScheme, .dark)
#else
        self
#endif
    }
}
