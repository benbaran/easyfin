import SwiftUI

#if os(tvOS)
/// Chapters and seeking with a preview picture, for the Apple TV remote.
struct PlaybackTimelineView: View {
    @State private var previewSeconds: Double
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var isDoneFocused: Bool
    @ScaledMetric private var chapterRowHeight = Style.iconButtonSize
    @Binding var isPresented: Bool
    let controller: PlaybackController

    init(controller: PlaybackController, isPresented: Binding<Bool>) {
        self.controller = controller
        _isPresented = isPresented
        _previewSeconds = State(initialValue: controller.currentPlaybackSeconds)
    }

    var body: some View {
        VStack(spacing: Style.spacing) {
            HStack {
                SectionTitle("Choose a moment")
                Spacer()
                Button {
                    isPresented = false
                } label: {
                    Text("Done")
                        .tapTarget()
                }
                .focused($isDoneFocused)
                .accessibilityIdentifier("timelineDoneButton")
            }

            if let previewImage = controller.previewImage {
                Image(uiImage: previewImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 420, maxHeight: 240)
                    .clipShape(RoundedRectangle(cornerRadius: Style.cornerRadius))
            }

            Text(PlaybackTime.text(previewSeconds))
                .font(.headline.monospacedDigit())
                .accessibilityIdentifier("timeline-preview-time")

            if let duration = controller.item.runTimeTicks.map({ Double($0) / 10_000_000 }),
               duration > 0 {
                HStack(spacing: Style.spacing) {
                    Button {
                        previewSeconds = max(0, previewSeconds - 30)
                    } label: {
                        Label("30 seconds back", systemImage: "gobackward.30")
                    }
                    Button {
                        previewSeconds = min(duration, previewSeconds + 30)
                    } label: {
                        Label("30 seconds forward", systemImage: "goforward.30")
                    }
                }
                .onChange(of: previewSeconds) { _, seconds in
                    Task { await controller.loadPreview(at: seconds) }
                }

                Button("Play from Here") {
                    controller.seek(to: previewSeconds)
                    isPresented = false
                }
                .prominentButton()
            }

            if !controller.playbackContext.chapters.isEmpty {
                ScrollView { chapterList }
                    // A short list shouldn't leave an empty space below it.
                    .frame(maxHeight: chapterListHeight)
            }
        }
        .panel(.thickMaterial)
        .padding()
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .focusSection()
        .defaultFocus($isDoneFocused, true)
        .onAppear {
            isDoneFocused = true
        }
        .onExitCommand {
            isPresented = false
            isDoneFocused = false
        }
    }

    /// Very large text puts the time under the name, so neither breaks apart.
    private var chapterLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout())
    }

    private var chapterListHeight: CGFloat {
        let rowHeight = chapterRowHeight * (dynamicTypeSize.isAccessibilitySize ? 2 : 1)
        return min(280, rowHeight * CGFloat(controller.playbackContext.chapters.count))
    }

    private var chapterList: some View {
        VStack(spacing: 0) {
            ForEach(controller.playbackContext.chapters) { chapter in
                Button {
                    controller.seek(to: chapter.seconds)
                    isPresented = false
                } label: {
                    chapterLayout {
                        Text(chapter.name)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(PlaybackTime.text(chapter.seconds))
                            .fixedSize()
                            .foregroundStyle(Style.detail)
                            .monospacedDigit()
                    }
                    .frame(minHeight: chapterRowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
#endif
