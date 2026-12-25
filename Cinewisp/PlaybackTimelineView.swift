import SwiftUI

/// Chapters and scrubbing with a preview picture.
struct PlaybackTimelineView: View {
    @State private var previewSeconds: Double
    @FocusState private var isDoneFocused: Bool
    @Binding var isPresented: Bool
    let controller: PlaybackController

    init(controller: PlaybackController, isPresented: Binding<Bool>) {
        self.controller = controller
        _isPresented = isPresented
        _previewSeconds = State(initialValue: controller.currentPlaybackSeconds)
    }

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Choose a moment")
                    .font(.title2.bold())
                Spacer()
                Button("Done") {
                    isPresented = false
                }
                .focused($isDoneFocused)
                .accessibilityIdentifier("timelineDoneButton")
            }

            if let previewImage = controller.previewImage {
                Image(uiImage: previewImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 420, maxHeight: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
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
                HStack(spacing: 24) {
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

                Button("Play from here") {
                    controller.seek(to: previewSeconds)
                    isPresented = false
                }
                .buttonStyle(.borderedProminent)
            }

            if !controller.playbackContext.chapters.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(controller.playbackContext.chapters) { chapter in
                            Button {
                                let seconds = Double(chapter.startTicks) / 10_000_000
                                previewSeconds = seconds
                                controller.seek(to: seconds)
                                isPresented = false
                            } label: {
                                HStack {
                                    Text(chapter.name)
                                    Spacer()
                                    Text(timeString(Double(chapter.startTicks) / 10_000_000))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
        }
        .padding(28)
        .frame(maxWidth: 640)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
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

    private func timeString(_ seconds: Double) -> String {
        let total = max(Int(seconds), 0)
        return String(format: "%d:%02d:%02d", total / 3_600, (total % 3_600) / 60, total % 60)
    }
}
