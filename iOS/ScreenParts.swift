import SwiftUI

struct ProfileButton: ViewModifier {
    @State private var isShowingProfile = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isShowingProfile = true
                    } label: {
                        Label("Profile", systemImage: "person.crop.circle")
                    }
                    .accessibilityIdentifier("profileButton")
                }
            }
            .popup(isPresented: $isShowingProfile) {
                AccountView()
            }
    }
}

struct ReadableRows: ViewModifier {
    @State private var room = Room()

    /// What the list can use, next to a sidebar if there is one.
    private struct Room: Equatable {
        var width: CGFloat = 0
        var leadingInset: CGFloat = 0
        var trailingInset: CGFloat = 0
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Room.self) {
                Room(width: $0.size.width, leadingInset: $0.safeAreaInsets.leading, trailingInset: $0.safeAreaInsets.trailing)
            } action: { room = $0 }
            // Margins count from the edge of the screen, so they include the part under a sidebar.
            .contentMargins(.leading, margin(besides: room.leadingInset), for: .scrollContent)
            .contentMargins(.trailing, margin(besides: room.trailingInset), for: .scrollContent)
    }

    /// The system's own margins are right for anything narrower.
    private func margin(besides inset: CGFloat) -> CGFloat? {
        room.width > Style.listWidth ? inset + (room.width - Style.listWidth) / 2 : nil
    }
}
