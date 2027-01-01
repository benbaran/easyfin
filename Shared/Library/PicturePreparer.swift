import CinewispCore
import Foundation

/// Saves pictures before someone reaches them, and what's in each library for when it can't be reached. Only works
/// whenever nothing else needs the connection.
@MainActor
final class PicturePreparer {
    struct Picture {
        let item: JellyfinItem
        /// As for `JellyfinClient.prepareArtwork`.
        var type = "Primary"
        var width = Style.posterPictureWidth

        fileprivate var id: String { "\(item.id)-\(type)-\(width)" }
    }

    /// Long enough for Home and a few libraries. What someone opened last matters most.
    private static let waitingLimit = 400
    /// A few screens of posters.
    private static let libraryPreviewCount = 40
    /// A library this large still takes little room, and the server answers a few dozen questions.
    private static let savedTitleLimit = 5_000
    /// The rest of a library is only for browsing without a connection, so it may be a little old.
    private static let savedTitlesLifetime: TimeInterval = 24 * 60 * 60
    /// The server is probably gone, so the next list that loads starts again.
    private static let failureLimit = 3

    private let account: AccountModel
    private let pause: Duration
    /// Whether nothing more important is going on.
    var canWork: @MainActor () -> Bool = { true }
    private var waiting: [Picture] = []
    private var finished: Set<String> = []
    /// Where to go on in each library.
    private var waitingLibraries: [(library: JellyfinItem, startIndex: Int)] = []
    private let filterStore: LibraryFilterStore
    private var work: Task<Void, Never>?

    init(account: AccountModel, filterStore: LibraryFilterStore, pause: Duration = .seconds(2)) {
        self.account = account
        self.filterStore = filterStore
        self.pause = pause
    }

    /// The pictures of cards that are about to be on screen, or just below it.
    func prepare(_ items: [JellyfinItem], as shape: MediaCard.Shape) {
        prepare(items.map { Picture(item: shape.pictured($0), type: shape.pictureType, width: shape.pictureWidth) })
    }

    /// The large pictures and drawn names on the pages of these titles.
    func preparePages(of items: [JellyfinItem]) {
        prepare(items.flatMap { item in
            [
                Picture(item: item, type: "Backdrop", width: Style.scenePictureWidth),
                Picture(item: item, type: "Logo", width: Style.logoPictureWidth)
            ]
        }, first: false)
    }

    static let libraryPictureType = "Backdrop"
    static var libraryPictureWidth: Int { Style.pictureWidth(for: Style.libraryWidth) }

    /// The scenes on the cards of libraries.
    func prepareLibraryCards(showing items: [JellyfinItem]) {
        prepare(items.map { Picture(item: $0, type: Self.libraryPictureType, width: Self.libraryPictureWidth) })
    }

    /// The beginning of each library, after everything else.
    func prepareLibraries(_ libraries: [JellyfinItem]) {
        waitingLibraries += libraries.filter { library in
            !finished.contains(library.id) && !waitingLibraries.contains { $0.library.id == library.id }
        }
        .map { ($0, 0) }
        begin()
    }

    /// - Parameter first: Whether these matter more than what's already waiting.
    func prepare(_ pictures: [Picture], first: Bool = true) {
        guard account.session != nil else { return }
        var known = finished
        waiting = ((first ? pictures + waiting : waiting + pictures).filter { known.insert($0.id).inserted })
        waiting.removeLast(max(waiting.count - Self.waitingLimit, 0))
        begin()
    }

    private func begin() {
        guard work == nil, !waiting.isEmpty || !waitingLibraries.isEmpty else { return }
        // Background work may get no time at all on a busy device. This only waits for the library, one picture at a time.
        work = Task(priority: .utility) {
            await saveWaiting()
            if !Task.isCancelled {
                work = nil
            }
        }
    }

    /// Forgets everything, because someone else is signed in now.
    func clear() {
        work?.cancel()
        work = nil
        waiting = []
        waitingLibraries = []
        finished = []
    }

    private func saveWaiting() async {
        var failures = 0
        while !waiting.isEmpty || !waitingLibraries.isEmpty, !Task.isCancelled {
            guard canWork(), let client = account.client else {
                try? await Task.sleep(for: pause)
                continue
            }
            do {
                if waiting.isEmpty {
                    let next = waitingLibraries.removeFirst()
                    try await openLibrary(next.library, at: next.startIndex, with: client)
                } else {
                    let picture = waiting.removeFirst()
                    finished.insert(picture.id)
                    try await client.prepareArtwork(for: picture.item, type: picture.type, maxWidth: picture.width)
                }
                failures = 0
            } catch {
                guard !Task.isCancelled else { return }
                failures += 1
            }
            if failures == Self.failureLimit {
                waiting = []
                waitingLibraries = []
                finished = []
            }
        }
    }

    /// Finds what its page shows first, in the order that was chosen there.
    /// Asks for the same pages as the library's own screen, so they're there when it opens without a connection.
    private func openLibrary(_ library: JellyfinItem, at startIndex: Int, with client: JellyfinClient) async throws {
        finished.insert(library.id)
        let isBeginning = startIndex == 0
        let page = try await (isBeginning ? client : client.reusingAnswers(for: Self.savedTitlesLifetime)).itemPage(
            parentID: library.id, filters: filterStore.load(for: library.id), startIndex: startIndex
        )
        guard !Task.isCancelled else { return }
        let next = startIndex + page.items.count
        if !page.items.isEmpty, next < min(page.totalRecordCount, Self.savedTitleLimit) {
            // The beginning of every other library comes first.
            waitingLibraries.append((library, next))
        }
        if isBeginning {
            prepare(Array(page.items.prefix(Self.libraryPreviewCount)), as: .poster)
        }
    }
}

extension MediaCard.Shape {
    var isWide: Bool { self == .wide || self == .episode }

    /// As for `JellyfinClient.artworkData`.
    var pictureType: String { self == .wide || self == .episode ? "Wide" : "Primary" }

    @MainActor
    var pictureWidth: Int {
        switch self {
        case .wide, .episode: Style.pictureWidth(for: Style.wideCardWidth)
        case .poster, .recent: Style.posterPictureWidth
        }
    }

    /// The title whose picture a card shows.
    func pictured(_ item: JellyfinItem) -> JellyfinItem {
        self == .recent ? item.posterSource : item
    }
}
