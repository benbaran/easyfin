import Foundation

/// Subtitles from a file on this device. Apple's player can't read those itself.
public struct SubtitleCues: Equatable, Sendable {
    struct Cue: Equatable, Sendable {
        let start: Double
        let end: Double
        let text: String
    }

    let cues: [Cue]

    /// - Parameter text: The contents of a WebVTT file.
    public init(_ text: String) {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var cues: [Cue] = []
        var index = 0
        while index < lines.count {
            defer { index += 1 }
            guard let times = Self.times(in: lines[index]) else { continue }
            var spoken: [String] = []
            while index + 1 < lines.count, !lines[index + 1].trimmingCharacters(in: .whitespaces).isEmpty {
                index += 1
                spoken.append(Self.plain(lines[index]))
            }
            let text = spoken.filter { !$0.isEmpty }.joined(separator: "\n")
            if !text.isEmpty {
                cues.append(Cue(start: times.start, end: times.end, text: text))
            }
        }
        self.cues = cues.sorted { $0.start < $1.start }
    }

    /// What to show at a moment, or `nil` while nobody speaks. People who talk at once share the screen.
    public func text(at seconds: Double) -> String? {
        let current = cues.filter { $0.start <= seconds && seconds < $0.end }
        return current.isEmpty ? nil : current.map(\.text).joined(separator: "\n")
    }

    private static func times(in line: String) -> (start: Double, end: Double)? {
        let parts = line.components(separatedBy: "-->")
        guard parts.count == 2,
              let start = seconds(parts[0]),
              // Where to place the text may follow the end.
              let end = parts[1].split(separator: " ").first.flatMap({ seconds(String($0)) }),
              end > start else { return nil }
        return (start, end)
    }

    private static func seconds(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":")
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part) else { return nil }
            total = total * 60 + value
        }
        return total
    }

    /// Without styling such as `<i>`, and with symbols such as `&amp;` written out.
    private static func plain(_ line: String) -> String {
        let text = line
            .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\{\\\\[^}]*\\}", with: "", options: .regularExpression)
        return [("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&lrm;", ""), ("&rlm;", ""), ("&amp;", "&")]
            .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
            .trimmingCharacters(in: .whitespaces)
    }
}
