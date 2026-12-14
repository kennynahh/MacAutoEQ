import Foundation

public enum ParametricEQParseError: Error, Equatable {
    case noFilters
    case malformedLine(lineNumber: Int, line: String)
    case unknownFilterType(lineNumber: Int, type: String)
}

/// Parses the Equalizer APO style text that AutoEQ publishes as "<name> ParametricEQ.txt":
///
///     Preamp: -6.1 dB
///     Filter 1: ON LSC Fc 105 Hz Gain 6.4 dB Q 0.70
///     Filter 2: ON PK Fc 8800 Hz Gain 5.1 dB Q 1.42
///
/// Blank lines, comments (`#`) and lines that are neither Preamp nor Filter are ignored.
public enum ParametricEQParser {

    public static func parse(_ text: String) throws -> ParametricPreset {
        var preamp = 0.0
        var bands: [FilterBand] = []

        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for (index, rawLine) in lines.enumerated() {
            let lineNumber = index + 1
            let line = rawLine.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            if line.isEmpty || line.hasPrefix("#") { continue }

            let lower = line.lowercased()
            if lower.hasPrefix("preamp:") {
                guard let value = parsePreamp(line) else {
                    throw ParametricEQParseError.malformedLine(lineNumber: lineNumber, line: line)
                }
                preamp = value
            } else if lower.hasPrefix("filter") {
                bands.append(try parseFilter(line, lineNumber: lineNumber))
            }
        }

        guard !bands.isEmpty else { throw ParametricEQParseError.noFilters }
        return ParametricPreset(preamp: preamp, bands: bands)
    }

    // "Preamp: -6.1 dB"
    private static func parsePreamp(_ line: String) -> Double? {
        let tokens = line.split(whereSeparator: \.isWhitespace)
        guard tokens.count >= 2 else { return nil }
        return Double(tokens[1])
    }

    // "Filter 1: ON PK Fc 8800 Hz Gain 5.1 dB Q 1.42"
    private static func parseFilter(_ line: String, lineNumber: Int) throws -> FilterBand {
        // Everything after the first ':' is the filter definition.
        guard let colon = line.firstIndex(of: ":") else {
            throw ParametricEQParseError.malformedLine(lineNumber: lineNumber, line: line)
        }
        let tokens = line[line.index(after: colon)...].split(whereSeparator: \.isWhitespace).map(String.init)
        guard tokens.count >= 2 else {
            throw ParametricEQParseError.malformedLine(lineNumber: lineNumber, line: line)
        }

        let isEnabled = tokens[0].uppercased() == "ON"
        let typeToken = tokens[1].uppercased()
        guard let type = FilterType(rawValue: typeToken) else {
            throw ParametricEQParseError.unknownFilterType(lineNumber: lineNumber, type: tokens[1])
        }

        func value(after key: String) -> Double? {
            guard let i = tokens.firstIndex(where: { $0.caseInsensitiveCompare(key) == .orderedSame }),
                  i + 1 < tokens.count else { return nil }
            return Double(tokens[i + 1])
        }

        guard let frequency = value(after: "Fc") else {
            throw ParametricEQParseError.malformedLine(lineNumber: lineNumber, line: line)
        }
        let gain = value(after: "Gain") ?? 0
        let q = value(after: "Q")

        return FilterBand(type: type.canonical, frequency: frequency, gain: gain, q: q, isEnabled: isEnabled)
    }
}
