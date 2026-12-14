import Foundation

/// Filter types that can appear in an AutoEQ / Equalizer APO "ParametricEQ.txt" file.
/// AutoEQ itself only emits PK, LSC and HSC; the others are accepted so hand-edited
/// files from Equalizer APO still parse.
public enum FilterType: String, Codable, Sendable, CaseIterable {
    case peaking = "PK"
    case lowShelf = "LSC"
    case highShelf = "HSC"
    case lowShelfLegacy = "LS"
    case highShelfLegacy = "HS"
    case lowPass = "LP"
    case highPass = "HP"
    case lowPassQ = "LPQ"
    case highPassQ = "HPQ"
    case notch = "NO"

    /// Collapses legacy aliases onto the canonical shelf types.
    public var canonical: FilterType {
        switch self {
        case .lowShelfLegacy: return .lowShelf
        case .highShelfLegacy: return .highShelf
        default: return self
        }
    }
}

/// One band of a parametric EQ.
public struct FilterBand: Equatable, Codable, Sendable {
    public var type: FilterType
    /// Centre / corner frequency in Hz.
    public var frequency: Double
    /// Gain in dB. Zero for filter types that have no gain (pass, notch).
    public var gain: Double
    /// Quality factor. `nil` when the file gives none (e.g. plain LP/HP).
    public var q: Double?
    public var isEnabled: Bool

    public init(type: FilterType, frequency: Double, gain: Double, q: Double?, isEnabled: Bool = true) {
        self.type = type
        self.frequency = frequency
        self.gain = gain
        self.q = q
        self.isEnabled = isEnabled
    }
}

/// A full parametric preset: a preamp plus an ordered list of bands.
public struct ParametricPreset: Equatable, Codable, Sendable {
    /// Preamp in dB (AutoEQ always makes this <= 0 to avoid clipping).
    public var preamp: Double
    public var bands: [FilterBand]

    public init(preamp: Double, bands: [FilterBand]) {
        self.preamp = preamp
        self.bands = bands
    }
}

/// One headphone result listed in AutoEQ's results/INDEX.md.
public struct AutoEQEntry: Equatable, Hashable, Codable, Sendable {
    /// Headphone name as AutoEQ lists it, e.g. "Sennheiser HD 650".
    public var name: String
    /// Who measured it, e.g. "oratory1990" or "crinacle".
    public var source: String
    /// Measurement rig, when the index names one (e.g. "GRAS 43AG-7").
    public var rig: String?
    /// Path under `results/`, decoded, e.g. "oratory1990/over-ear/Sennheiser HD 650".
    public var path: String

    public init(name: String, source: String, rig: String?, path: String) {
        self.name = name
        self.source = source
        self.rig = rig
        self.path = path
    }
}
