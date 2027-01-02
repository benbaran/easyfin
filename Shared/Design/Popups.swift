import SwiftUI

/// Shows a popup while there's a value for it.
@MainActor
func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
    Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
}

extension View {
    /// Something to choose or read before going back to this screen. Apple TV would squeeze a sheet into a small box,
    /// so it uses the whole screen there.
    func popup(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> some View
    ) -> some View {
#if os(tvOS)
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss) {
            content().opaqueScreen()
        }
#elseif os(macOS)
        sheet(isPresented: isPresented, onDismiss: onDismiss) { content().popupSize() }
#else
        sheet(isPresented: isPresented, onDismiss: onDismiss) { content().fadesAtTop() }
#endif
    }

    func popup<Item: Identifiable>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> some View) -> some View {
#if os(tvOS)
        fullScreenCover(item: item) {
            content($0).opaqueScreen()
        }
#elseif os(macOS)
        sheet(item: item) { content($0).popupSize() }
#else
        sheet(item: item) { content($0).fadesAtTop() }
#endif
    }

    /// Keeps a swipe from closing the popup and losing what someone typed. Its buttons still close it.
    @ViewBuilder
    func keepsTyping(_ hasTyped: Bool) -> some View {
#if os(tvOS)
        self
#else
        interactiveDismissDisabled(hasTyped)
#endif
    }

    /// Apple TV would otherwise show the screen behind through this one.
    @ViewBuilder
    func opaqueScreen() -> some View {
#if os(tvOS)
        presentationBackground(.ultraThickMaterial)
#else
        self
#endif
    }

#if os(macOS)
    /// Sheets on a Mac are only as large as what's in them, and a list has no size of its own.
    func popupSize() -> some View {
        modifier(PopupSize())
    }
#endif

    /// A sheet that starts at half height. The system would let the screen behind show through it.
    @ViewBuilder
    func shortSheet() -> some View {
#if os(iOS)
        presentationDetents([.medium, .large])
            .presentationBackground(Style.page)
#elseif os(macOS)
        preference(key: ShortPopupKey.self, value: true)
#else
        self
#endif
    }
}
