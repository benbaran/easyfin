import CinewispCore
import CoreGraphics
import Foundation
import Observation

/// The small pictures that show where someone lands in a video. The server puts many of them on one sheet.
@MainActor
@Observable
final class PlaybackPreviews {
    /// Loads a sheet by its number.
    typealias Loader = @MainActor (Int) async -> Data?

    private static let secondsBeforePreparing = 15.0
    private static let nearbySheets = 3

    private(set) var image: PlatformImage?
    /// The picture the server made of many moments, and which moment to show from it.
    private var sheet: (index: Int, picture: CGImage)?
    private var position: TrickplayTilePosition?
    /// Sheets that already arrived, by number.
    private var sheets: [Int: Data] = [:]
    private var requested: Set<Int> = []
    private var loading: Set<Int> = []
    private var itemID: String?

    /// Forgets everything, because another video starts.
    func begin(itemID: String) {
        self.itemID = itemID
        sheet = nil
        position = nil
        image = nil
        sheets = [:]
        requested = []
        loading = []
    }

    func show(_ seconds: Double, of trickplay: TrickplaySpec?, load: Loader?) async {
        guard let trickplay, let position = trickplay.tilePosition(for: seconds) else {
            image = nil
            return
        }
        self.position = position
        if sheet?.index == position.tileIndex {
            show(from: trickplay)
            return
        }
        image = nil
        await loadSheet(position.tileIndex, of: trickplay, load: load)
    }

    /// Loads the pictures around this moment, once the video itself has plenty ready.
    /// - Parameters:
    ///   - ready: How many seconds of the video already arrived.
    ///   - left: How many seconds are left. Near the end, there's less to wait for.
    func prepare(around seconds: Double, of trickplay: TrickplaySpec?, ready: Double, left: Double, load: Loader?) {
        guard let trickplay, loading.isEmpty, !NetworkConditions.shared.isDataLimited,
              ready >= min(Self.secondsBeforePreparing, left - 1),
              let current = trickplay.tilePosition(for: seconds)?.tileIndex else { return }
        let nearby = max(current - Self.nearbySheets, 0)...current + Self.nearbySheets
        sheets = sheets.filter { nearby.contains($0.key) }
        requested.formIntersection(nearby)
        let next = nearby.filter { $0 < trickplay.tileCount && sheets[$0] == nil && !requested.contains($0) }
            .min { abs($0 - current) < abs($1 - current) }
        guard let next else { return }
        // A sheet that's missing isn't asked for again until someone wants it.
        requested.insert(next)
        Task { await loadSheet(next, of: trickplay, load: load) }
    }

    private func loadSheet(_ index: Int, of trickplay: TrickplaySpec, load: Loader?) async {
        // Dragging asks many times a second, but each sheet is needed only once.
        if sheets[index] == nil {
            guard let load, loading.insert(index).inserted else { return }
            let itemID = itemID
            let data = await load(index)
            // Another episode may have started.
            guard itemID == self.itemID else { return }
            loading.remove(index)
            sheets[index] = data
        }
        // The viewer may have moved on to another part, or not be looking for one.
        guard position?.tileIndex == index, sheet?.index != index,
              let picture = sheets[index].flatMap(PlatformImage.init(data:))?.cgImage else { return }
        sheet = (index, picture)
        show(from: trickplay)
    }

    private func show(from trickplay: TrickplaySpec) {
        guard let sheet, let position else { return }
        let area = CGRect(
            x: position.column * trickplay.thumbnailWidth,
            y: position.row * trickplay.thumbnailHeight,
            width: trickplay.thumbnailWidth,
            height: trickplay.thumbnailHeight
        )
        image = sheet.picture.cropping(to: area).map { PlatformImage(cgImage: $0) }
    }
}
