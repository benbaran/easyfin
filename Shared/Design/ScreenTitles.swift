import SwiftUI

extension View {
    /// Names a main screen for its Back button and VoiceOver, and adds the Profile button. The tab bar already
    /// shows the name, so it isn't repeated at the top.
    /// - Parameter hasTopPicture: Whether a large picture takes care of the top of the screen.
    @ViewBuilder
    func mainTitle(_ title: String, hasTopPicture: Bool = false) -> some View {
#if os(tvOS)
        toolbar(.hidden, for: .navigationBar)
#elseif os(macOS)
        navigationTitle(title)
#else
        navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .hidesTitle()
            .modifier(ProfileButton())
            .modifier(ClearTopBar(isOn: !hasTopPicture))
#endif
    }

    /// The name at the top of any other screen.
    func screenTitle(_ title: String) -> some View {
        screenTitle(title, showsButton: false) { EmptyView() }
    }

    /// The name at the top of any other screen, with a button beside it.
    func screenTitle(
        _ title: String,
        showsButton: Bool = true,
        @ViewBuilder button: () -> some View
    ) -> some View {
#if os(tvOS)
        modifier(TVScreenTitle(title: title, showsButton: showsButton, button: button()))
#elseif os(macOS)
        navigationTitle(title)
            .toolbar {
                if showsButton {
                    ToolbarItem(placement: .primaryAction, content: button)
                }
            }
#else
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsButton {
                    ToolbarItem(placement: .primaryAction, content: button)
                }
            }
            .modifier(ClearTopBar(isOn: true))
#endif
    }

#if os(iOS)
    /// Names a page that starts with a large picture. The name shows once the picture is gone.
    func pictureTitle(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .modifier(TopFade(title: title))
    }
#endif

#if os(macOS)
    /// Names the window. The large picture reaches up behind the toolbar.
    func pictureTitle(_ title: String) -> some View {
        navigationTitle(title)
    }
#endif

#if !os(tvOS)
    /// Hides a title that the screen already makes obvious. Back buttons and VoiceOver still use it.
    @ViewBuilder
    func hidesTitle() -> some View {
        if #available(iOS 18.0, *) {
            toolbar(removing: .title)
        } else {
            toolbar {
                ToolbarItem(placement: .principal) {
                    Color.clear.accessibilityHidden(true)
                }
            }
        }
    }
#endif

#if os(iOS)
    /// Otherwise a sheet's Done button hides while someone searches.
    @ViewBuilder
    func keepsToolbarWhileSearching() -> some View {
        if #available(iOS 17.1, *) {
            searchPresentationToolbarBehavior(.avoidHidingContent)
        } else {
            self
        }
    }
#endif
}
