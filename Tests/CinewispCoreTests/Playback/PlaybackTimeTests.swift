import CinewispCore
import Testing

struct PlaybackTimeTests {
    @Test
    func readsLikeAClock() {
        #expect(PlaybackTime.text(0) == "0:00")
        #expect(PlaybackTime.text(245.9) == "4:05")
        #expect(PlaybackTime.text(3_845) == "1:04:05")
        #expect(PlaybackTime.text(-3) == "0:00")
        #expect(PlaybackTime.text(.nan) == "0:00")
    }

    @Test
    func findsTheChapterAtAMoment() {
        let context = PlaybackContext(
            chapters: [
                PlaybackChapter(id: 0, name: "Opening", startTicks: 50_000_000),
                PlaybackChapter(id: 1, name: "Ending", startTicks: 600_000_000)
            ],
            segments: [],
            trickplay: nil
        )
        #expect(context.chapter(at: 1) == nil)
        #expect(context.chapter(at: 59)?.name == "Opening")
        #expect(context.chapter(at: 60)?.name == "Ending")
    }
}
