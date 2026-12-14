import Foundation
import AutoEQImporter

enum FilterType: String, Codable, CaseIterable {
    case peaking = "PK"
    case lowShelf = "LSC"
    case highShelf = "HSC"
}

struct EQBand: Codable, Hashable {
    var type: FilterType
    var frequency: Double   // Hz
    var gain: Double        // dB
    var q: Double
}

struct EQPreset: Codable, Hashable, Identifiable {
    enum Origin: String, Codable { case builtIn, imported, autoEQ }

    var id = UUID()
    var name: String
    var preamp: Double      // dB, usually negative to avoid clipping
    var bands: [EQBand]
    var origin: Origin
    /// For AutoEQ downloads: who measured it, e.g. "oratory1990".
    var source: String? = nil

    var isUserPreset: Bool { origin != .builtIn }

    /// Shown in the preset menu. Adds the source so two measurements of the
    /// same headphone can be told apart.
    var menuLabel: String {
        if let source { return "\(name) (\(source))" }
        return name
    }

    // Fixed IDs so the selected built-in survives a relaunch.
    static let flat = EQPreset(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000F1A7")!,
        name: "Flat", preamp: 0, bands: [], origin: .builtIn
    )

    static let bassBoost = EQPreset(
        id: UUID(uuidString: "00000000-0000-0000-0000-0000000BA550")!,
        name: "Bass boost (demo)",
        preamp: -4,
        bands: [EQBand(type: .lowShelf, frequency: 105, gain: 4, q: 0.7)],
        origin: .builtIn
    )

    static let builtIns = [flat, bassBoost]
}

extension EQPreset {
    struct NoUsableFilters: Error, LocalizedError {
        var errorDescription: String? { "This preset has no filters this app can play yet." }
    }

    /// Converts the importer's model. Keeps enabled PK/LSC/HSC bands, the only
    /// types AutoEQ publishes; anything else (LP/HP/notch) is skipped for now.
    init(parametric: ParametricPreset, name: String, origin: Origin, source: String? = nil) throws {
        let bands: [EQBand] = parametric.bands.compactMap { band in
            guard band.isEnabled else { return nil }
            let type: FilterType
            switch band.type.canonical {
            case .peaking: type = .peaking
            case .lowShelf: type = .lowShelf
            case .highShelf: type = .highShelf
            default: return nil
            }
            return EQBand(type: type, frequency: band.frequency, gain: band.gain, q: band.q ?? 0.707)
        }
        guard !bands.isEmpty else { throw NoUsableFilters() }
        self.init(name: name, preamp: parametric.preamp, bands: bands, origin: origin, source: source)
    }
}

/// Parses a local AutoEQ "ParametricEQ.txt" file, e.g.
///
///     Preamp: -6.2 dB
///     Filter 1: ON LSC Fc 105 Hz Gain 5.5 dB Q 0.70
///
/// Uses the same parser as the online browser.
enum AutoEQParser {
    struct ParseError: Error, LocalizedError {
        var errorDescription: String? { "No filters found. Is this an AutoEQ ParametricEQ.txt file?" }
    }

    static func parse(_ text: String, name: String) throws -> EQPreset {
        let parametric: ParametricPreset
        do {
            parametric = try ParametricEQParser.parse(text)
        } catch {
            throw ParseError()
        }
        return try EQPreset(parametric: parametric, name: name, origin: .imported)
    }
}
