import Foundation

/// EQ settings remembered for one output device.
struct DeviceProfile: Codable, Equatable {
    var isEnabled = false
    var presetID: UUID = EQPreset.flat.id
    var tone = ToneSettings.default

    /// New devices start with the EQ off, so e.g. speakers stay untouched.
    static let `default` = DeviceProfile()
}

/// Saves user presets (file imports and AutoEQ downloads) as JSON in
/// ~/Library/Application Support/MenuBarEQ/presets.json, and per-device
/// settings in UserDefaults.
enum PresetStore {
    private static var fileURL: URL {
        let dir = URL.applicationSupportDirectory.appending(path: "MenuBarEQ", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "presets.json")
    }

    static func loadUserPresets() -> [EQPreset] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([EQPreset].self, from: data)) ?? []
    }

    static func saveUserPresets(_ presets: [EQPreset]) {
        let user = presets.filter(\.isUserPreset)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(user) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private enum Key {
        static let profiles = "deviceProfiles"
        static let followSystemOutput = "followSystemOutput"
        static let pinnedOutput = "pinnedOutputUID"
        // From the version before per-device settings.
        static let legacyPreset = "selectedPresetID"
        static let legacyOutput = "selectedOutputUID"
        static let legacyEnabled = "isEnabled"
        static let legacyTone = "toneSettings"
    }

    /// Keyed by Core Audio device UID, which stays the same across reboots and reconnects.
    static func loadProfiles() -> [String: DeviceProfile] {
        if let data = UserDefaults.standard.data(forKey: Key.profiles),
           let profiles = try? JSONDecoder().decode([String: DeviceProfile].self, from: data) {
            return profiles
        }
        return migrateLegacySettings()
    }

    static func saveProfiles(_ profiles: [String: DeviceProfile]) {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Key.profiles)
        }
    }

    static var followSystemOutput: Bool {
        get { UserDefaults.standard.object(forKey: Key.followSystemOutput) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Key.followSystemOutput) }
    }

    static var pinnedOutputUID: String? {
        get { UserDefaults.standard.string(forKey: Key.pinnedOutput) }
        set { UserDefaults.standard.set(newValue, forKey: Key.pinnedOutput) }
    }

    /// Carries the single global setting from the previous build over to the
    /// device it was used on.
    private static func migrateLegacySettings() -> [String: DeviceProfile] {
        let defaults = UserDefaults.standard
        guard let uid = defaults.string(forKey: Key.legacyOutput) else { return [:] }
        var profile = DeviceProfile()
        profile.isEnabled = defaults.bool(forKey: Key.legacyEnabled)
        if let id = defaults.string(forKey: Key.legacyPreset).flatMap(UUID.init(uuidString:)) {
            profile.presetID = id
        }
        if let data = defaults.data(forKey: Key.legacyTone),
           let tone = try? JSONDecoder().decode(ToneSettings.self, from: data) {
            profile.tone = tone
        }
        return [uid: profile]
    }
}
