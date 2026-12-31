#if os(macOS)
import AppKit
@testable import Cinewisp
import SwiftUI
import Testing

@MainActor
struct PageTests {
    @Test func refreshLoadsThePageThatIsOpenAgain() async {
        let navigation = MacNavigation()
        let loads = Loads()
        let window = Self.window(showing: RefreshedPage(navigation: navigation, loads: loads))
        defer { window.close() }
        #expect(await eventually { loads.count == 1 })

        navigation.refresh()
        #expect(await eventually { loads.count == 2 })
    }

    @Test func backLeavesOnePageAndStopsAtTheFirst() {
        let navigation = MacNavigation()
        navigation.path.append(CinewispPage.genre("Drama"))
        navigation.path.append(CinewispPage.albums)

        navigation.goBack()
        #expect(navigation.path.count == 1)
        navigation.goBack()
        navigation.goBack()
        #expect(navigation.path.isEmpty)
    }

    @Test func theKeyboardClosesAPlayerWhoseButtonsHaveFaded() async {
        let window = Self.window(showing: Color.black)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        defer { window.close() }
        window.fadeButtons(isVisible: false)
        #expect(await eventually { window.standardWindowButton(.closeButton)?.superview?.alphaValue == 0 })

        window.performClose(nil)
        #expect(await eventually { !window.isVisible })
    }

    @Test func aLongRowContinuesOnTheNextLine() {
        let row = WrappingRow(spacing: 10) {
            ForEach(0..<3, id: \.self) { _ in Color.clear.frame(width: 100, height: 20) }
        }
        #expect(NSHostingView(rootView: row.frame(width: 400)).fittingSize.height == 20)
        #expect(NSHostingView(rootView: row.frame(width: 210)).fittingSize.height == 50)
        #expect(NSHostingView(rootView: row.frame(width: 90)).fittingSize.height == 80)
    }

    /// Pages only load in a window that's open, so this one is transparent and far away from the screen.
    private static func window(showing page: some View) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: -9_000, y: -9_000, width: 300, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(rootView: page)
        window.orderFrontRegardless()
        return window
    }
}

@MainActor
private final class Loads {
    var count = 0
}

private struct RefreshedPage: View {
    let navigation: MacNavigation
    let loads: Loads

    var body: some View {
        Text("A page")
            .loadsPage { loads.count += 1 }
            .environment(\.refreshCount, navigation.refreshCount)
    }
}
#endif
