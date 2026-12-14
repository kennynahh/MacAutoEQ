import Foundation

/// Parses AutoEQ's results/INDEX.md and searches it by headphone name.
///
/// Each entry line looks like:
///
///     - [Sennheiser HD 650](./crinacle/GRAS%2043AG-7%20over-ear/Sennheiser%20HD%20650) by crinacle on GRAS 43AG-7
///     - [1MORE Aero (ANC Off)](./HypetheSonics/GRAS%20RA0045%20in-ear/1MORE%20Aero%20(ANC%20Off)) by HypetheSonics on GRAS RA0045
///
/// Note the second form: parentheses in the path are not escaped, so the link is
/// split on the last ") by " rather than the first ")".
public struct AutoEQIndex: Sendable {
    public let entries: [AutoEQEntry]

    public init(entries: [AutoEQEntry]) {
        self.entries = entries
    }

    public init(markdown: String) {
        self.entries = markdown
            .split(whereSeparator: \.isNewline)
            .compactMap { AutoEQIndex.parseLine(String($0)) }
    }

    static func parseLine(_ line: String) -> AutoEQEntry? {
        let line = line.trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix("- ["),
              let nameEnd = line.range(of: "](") else { return nil }

        let name = String(line[line.index(line.startIndex, offsetBy: 3)..<nameEnd.lowerBound])

        guard let byRange = line.range(of: ") by ", options: .backwards),
              byRange.lowerBound >= nameEnd.upperBound else { return nil }

        var rawPath = String(line[nameEnd.upperBound..<byRange.lowerBound])
        if rawPath.hasPrefix("./") { rawPath.removeFirst(2) }
        let path = rawPath.removingPercentEncoding ?? rawPath

        let attribution = String(line[byRange.upperBound...])
        let source: String
        let rig: String?
        if let on = attribution.range(of: " on ") {
            source = String(attribution[..<on.lowerBound])
            rig = String(attribution[on.upperBound...])
        } else {
            source = attribution
            rig = nil
        }

        guard !name.isEmpty, !path.isEmpty, !source.isEmpty else { return nil }
        return AutoEQEntry(name: name, source: source, rig: rig, path: path)
    }

    /// Case- and punctuation-insensitive search. Every word of the query must appear in the
    /// name ("hd650" matches "Sennheiser HD 650"). Results are ranked: exact name match,
    /// then names starting with the query, then the rest; ties go to the preferred sources.
    public func search(_ query: String, limit: Int = 50) -> [AutoEQEntry] {
        let queryTokens = query
            .split(whereSeparator: \.isWhitespace)
            .map { Self.normalize(String($0)) }
            .filter { !$0.isEmpty }
        guard !queryTokens.isEmpty else { return [] }
        let fullQuery = queryTokens.joined()

        let matches = entries.compactMap { entry -> (AutoEQEntry, Int)? in
            let name = Self.normalize(entry.name)
            guard queryTokens.allSatisfy({ name.contains($0) }) else { return nil }
            let matchRank: Int
            if name == fullQuery { matchRank = 0 }
            else if name.hasPrefix(fullQuery) { matchRank = 1 }
            else { matchRank = 2 }
            return (entry, matchRank)
        }

        let sorted = matches.sorted { a, b in
            if a.1 != b.1 { return a.1 < b.1 }
            let pa = Self.sourceRank(a.0.source), pb = Self.sourceRank(b.0.source)
            if pa != pb { return pa < pb }
            if a.0.name.count != b.0.name.count { return a.0.name.count < b.0.name.count }
            return a.0.name.localizedStandardCompare(b.0.name) == .orderedAscending
        }
        return Array(sorted.prefix(limit).map(\.0))
    }

    /// GUESS: preference order for measurement sources when the same headphone appears
    /// several times. Based on AutoEQ's README recommending oratory1990 first, then
    /// crinacle; the rest are alphabetical. Tune this once we see real usage.
    public static let preferredSources = ["oratory1990", "crinacle", "Rtings", "Innerfidelity", "Headphone.com Legacy"]

    static func sourceRank(_ source: String) -> Int {
        preferredSources.firstIndex { $0.caseInsensitiveCompare(source) == .orderedSame } ?? preferredSources.count
    }

    /// Lowercases and drops everything that is not a letter or digit.
    static func normalize(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }
}
