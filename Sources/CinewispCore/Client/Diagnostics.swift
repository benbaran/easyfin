import Foundation
import OSLog

/// Records what went wrong in the device's own log, without anything that identifies a person, their
/// library, or what they watch. Nothing is sent anywhere.
public enum Diagnostics {
    public enum Area: String, Sendable {
        case network, playback, storage
    }

    /// `action` is a fixed phrase, so names, addresses, and titles can't end up in it.
    public static func record(_ action: StaticString, in area: Area, error: Error?) {
        guard !(error is CancellationError) else { return }
        logger(area).error("\(action, privacy: .public) failed: \(summary(of: error), privacy: .public)")
    }

    /// Runs work the app can do without, noting a failure instead of hiding it.
    @discardableResult
    public static func attempt<T>(_ action: StaticString, in area: Area, _ work: () throws -> T) -> T? {
        do {
            return try work()
        } catch {
            record(action, in: area, error: error)
            return nil
        }
    }

    /// The kind of error only. System descriptions can contain addresses and file names.
    static func summary(of error: Error?) -> String {
        guard let error else { return "unknown" }
        if let error = error as? any DiagnosticError {
            return error.diagnosticSummary
        }
        return "\((error as NSError).domain) \((error as NSError).code)"
    }

    static func logger(_ area: Area) -> Logger {
        Logger(subsystem: "io.github.benbaran.easyfin", category: area.rawValue)
    }
}

/// An error that can say what kind it is without private details.
protocol DiagnosticError: Error {
    var diagnosticSummary: String { get }
}

extension DecodingError: DiagnosticError {
    var diagnosticSummary: String {
        switch self {
        case .typeMismatch: "decoding, type mismatch"
        case .valueNotFound: "decoding, value missing"
        case .keyNotFound: "decoding, key missing"
        case .dataCorrupted: "decoding, corrupted"
        @unknown default: "decoding"
        }
    }
}
