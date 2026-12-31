import SwiftUI

extension View {
    /// Sees keys and gestures for this window before anything in it does.
    /// - Parameter perform: Returns whether it took care of the event, so nothing else reacts to it.
    func onWindowEvents(_ kinds: NSEvent.EventTypeMask, perform: @escaping (NSEvent, NSWindow) -> Bool) -> some View {
        background(WindowEvents(kinds: kinds, perform: perform).accessibilityHidden(true))
    }
}

private struct WindowEvents: NSViewRepresentable {
    let kinds: NSEvent.EventTypeMask
    let perform: (NSEvent, NSWindow) -> Bool

    func makeNSView(context: Context) -> WindowEventsView { WindowEventsView(kinds: kinds, perform: perform) }

    func updateNSView(_ view: WindowEventsView, context: Context) { view.perform = perform }

    static func dismantleNSView(_ view: WindowEventsView, coordinator: ()) { view.stop() }
}

private final class WindowEventsView: NSView {
    var perform: (NSEvent, NSWindow) -> Bool
    private let kinds: NSEvent.EventTypeMask
    private var monitor: Any?

    init(kinds: NSEvent.EventTypeMask, perform: @escaping (NSEvent, NSWindow) -> Bool) {
        self.kinds = kinds
        self.perform = perform
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: kinds) { [weak self] event in
            guard let self, let window, event.window === window, perform(event, window) else { return event }
            return nil
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }
}
