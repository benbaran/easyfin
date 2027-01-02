/// Everything that's here of one title, or on its way. Usually that's one video, and more if the library splits the title.
public struct TitleDownload: Equatable, Sendable {
    public let records: [DownloadRecord]

    public init?(_ records: [DownloadRecord]) {
        guard !records.isEmpty else { return nil }
        self.records = records
    }

    /// What someone would want to know first.
    public var state: DownloadRecord.State {
        let order: [DownloadRecord.State] = [.failed, .downloading, .waiting, .paused]
        return order.first { state in records.contains { $0.state == state } } ?? .finished
    }

    /// Between 0 and 1.
    public var progress: Double {
        records.map { $0.progress ?? 0 }.reduce(0, +) / Double(records.count)
    }
}
