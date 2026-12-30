import SwiftUI

extension View {
    /// Page Up, Page Down, Home, and End move the page even while the sidebar has the keyboard, as in other Mac apps.
    func movesWithPageKeys() -> some View {
        background(PageKeys().accessibilityHidden(true))
    }
}

private struct PageKeys: NSViewRepresentable {
    func makeNSView(context: Context) -> PageKeysView { PageKeysView() }

    func updateNSView(_ view: PageKeysView, context: Context) {}

    static func dismantleNSView(_ view: PageKeysView, coordinator: ()) { view.stop() }
}

private final class PageKeysView: NSView {
    private enum Move {
        case up, down, start, end

        init?(_ event: NSEvent) {
            switch event.specialKey {
            case .pageUp?: self = .up
            case .pageDown?: self = .down
            case .home?: self = .start
            case .end?: self = .end
            default: return nil
            }
        }
    }

    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === window, !event.modifierFlags.contains(.command),
                  let move = Move(event), scroll(move) else { return event }
            return nil
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }

    private func scroll(_ move: Move) -> Bool {
        // Home and End move within text that's being typed.
        if window?.firstResponder is NSText, move == .start || move == .end { return false }
        guard let page = window?.contentView.flatMap(Self.page(in:)), let document = page.documentView else { return false }
        let clip = page.contentView
        let insets = clip.contentInsets
        let top = -insets.top
        let bottom = max(top, document.frame.height - clip.bounds.height + insets.bottom)
        // A little of what was on screen stays, to keep the place.
        let step = (clip.bounds.height - insets.top - insets.bottom) * 0.9
        let target = switch move {
        case .up: clip.bounds.origin.y - step
        case .down: clip.bounds.origin.y + step
        case .start: top
        case .end: bottom
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.2
            clip.animator().setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: min(max(target, top), bottom)))
        } completionHandler: {
            MainActor.assumeIsolated { page.reflectScrolledClipView(clip) }
        }
        return true
    }

    /// The largest part of the window that scrolls up and down, besides the sidebar.
    private static func page(in view: NSView) -> NSScrollView? {
        var found: [NSScrollView] = []
        func search(_ view: NSView) {
            guard !view.isHidden else { return }
            if let scrollView = view as? NSScrollView, !(scrollView.documentView is NSOutlineView),
               let document = scrollView.documentView, document.frame.height > scrollView.contentView.bounds.height {
                found.append(scrollView)
            }
            view.subviews.forEach(search)
        }
        search(view)
        return found.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }
}
