import SwiftUI

/// Chapters and scrubbing with a preview picture.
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

            Text(timeString(previewSeconds))
                .font(.headline.monospacedDigit())
                .accessibilityIdentifier("timeline-preview-time")

            if let duration = controller.item.runTimeTicks.map({ Double($0) / 10_000_000 }),
               duration > 0 {
#if os(iOS)
                Slider(
                    value: $previewSeconds,
                    in: 0...duration,
                    step: Double(controller.playbackContext.trickplay?.intervalMilliseconds ?? 1_000) / 1_000
                )
                .accessibilityLabel("Playback position")
                .onChange(of: previewSeconds) { _, seconds in
                    Task { await controller.loadPreview(at: seconds) }
                }
#else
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
#endif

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
#if os(tvOS)
        .focusSection()
        .defaultFocus($isDoneFocused, true)
        .onAppear {
            isDoneFocused = true
        }
        .onExitCommand {
            isPresented = false
            isDoneFocused = false
        }
#endif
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
                let seconds = Double(chapter.startTicks) / 10_000_000
                Button {
                    previewSeconds = seconds
                    controller.seek(to: seconds)
                    isPresented = false
                } label: {
                    chapterLayout {
                        Text(chapter.name)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(timeString(seconds))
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

    private func timeString(_ seconds: Double) -> String {
        let total = max(Int(seconds), 0)
        return String(format: "%d:%02d:%02d", total / 3_600, (total % 3_600) / 60, total % 60)
    }
}
