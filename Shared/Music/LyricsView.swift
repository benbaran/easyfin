import CinewispCore
import SwiftUI

/// The words of a song, which follow along if the library knows when each line is sung. Choosing a line goes there.
struct LyricsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let controller: PlaybackController
    let lyrics: Lyrics

    var body: some View {
        let current = controller.currentLyric?.id
        ScrollViewReader { list in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Style.spacing) {
                    ForEach(lyrics.lines) { line in
                        row(line, isCurrent: line.id == current)
                            .id(line.id)
                    }
                }
                .padding()
                .frame(maxWidth: Style.readableWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .onAppear { list.scrollTo(current, anchor: .center) }
            .onChange(of: current) { _, current in
                withAnimation(reduceMotion ? nil : .default) { list.scrollTo(current, anchor: .center) }
            }
        }
        .accessibilityIdentifier("lyrics")
#if os(tvOS)
        .focusSection()
#endif
    }

    @ViewBuilder
    private func row(_ line: Lyrics.Line, isCurrent: Bool) -> some View {
        if line.text.isEmpty {
            // Only the space between two verses.
            Text(" ")
                .accessibilityHidden(true)
        } else if let start = line.start {
            Button { controller.seek(to: start) } label: { words(line, isCurrent: isCurrent) }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
                .accessibilityIdentifier("lyric-\(line.id)")
        } else {
            words(line, isCurrent: true)
#if os(tvOS)
                // The remote scrolls by moving from line to line.
                .focusable()
#endif
                .accessibilityIdentifier("lyric-\(line.id)")
        }
    }

    private func words(_ line: Lyrics.Line, isCurrent: Bool) -> some View {
        Text(line.text)
            .font(lyrics.isTimed ? .title3.bold() : .body)
            .opacity(isCurrent ? 1 : 0.5)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }
}
