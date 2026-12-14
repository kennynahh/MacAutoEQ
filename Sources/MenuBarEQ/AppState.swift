import SwiftUI
import AppKit
import CoreAudio
import UniformTypeIdentifiers

/// Everything the panel shows. The on/off switch, preset and tone always
/// belong to the active output device, and are saved per device.
@MainActor
final class AppState: ObservableObject {
    @Published var isEnabled = false {
        didSet {
            guard !isLoadingProfile, isEnabled != oldValue else { return }
            applyEngineState()
            saveProfile()
        }
    }
    @Published var presets: [EQPreset] = EQPreset.builtIns
    @Published var selectedPresetID: EQPreset.ID {
        didSet {
            guard !isLoadingProfile else { return }
            engine.update(preset: effectivePreset)
            saveProfile()
        }
    }
    /// 3-band tone EQ stacked on top of the selected preset.
    @Published var tone = ToneSettings.default {
        didSet {
            guard !isLoadingProfile, tone != oldValue else { return }
            engine.update(preset: effectivePreset)
            saveProfile()
        }
    }

    @Published private(set) var outputs: [AudioDevice] = []
    /// The device being equalized right now.
    @Published private(set) var activeOutputUID: String?
    /// When on, the EQ follows whatever macOS uses as its output.
    @Published private(set) var followSystemOutput = PresetStore.followSystemOutput

    @Published var lastError: String?
    /// Swaps the panel to the AutoEQ browser.
    @Published var isBrowsingAutoEQ = false

    let browser = AutoEQBrowserModel()
    private let engine: EQEngine
    private var profiles = PresetStore.loadProfiles()
    private var isLoadingProfile = false

    init(engine: EQEngine = TapEQEngine()) {
        self.engine = engine
        self.selectedPresetID = EQPreset.flat.id
        self.presets = EQPreset.builtIns + PresetStore.loadUserPresets()

        engine.onFailure = { [weak self] message in
            Task { @MainActor in
                guard let self else { return }
                self.lastError = message
                self.setEnabledWithoutSaving(false)
                self.refreshDevices()
            }
        }

        // Follow plug/unplug and changes of the system output (e.g. headphones connecting).
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
                Task { @MainActor in self?.refreshDevices() }
            }
        }

        refreshDevices()
    }

    var selectedPreset: EQPreset {
        presets.first { $0.id == selectedPresetID } ?? .flat
    }

    /// What the engine actually plays: the preset's filters, then the tone bands.
    var effectivePreset: EQPreset {
        selectedPreset.stacked(with: tone)
    }

    var activeOutput: AudioDevice? {
        outputs.first { $0.uid == activeOutputUID }
    }

    // MARK: - Output devices

    /// Re-reads devices and switches to the right one: the system output when
    /// following, otherwise the pinned device (or the system output if the
    /// pinned one is unplugged).
    func refreshDevices() {
        outputs = AudioDevices.outputDevices()
        let systemUID = outputs.first { $0.id == AudioDevices.defaultOutputDeviceID() }?.uid ?? outputs.first?.uid

        var target = systemUID
        if !followSystemOutput, let pinned = PresetStore.pinnedOutputUID, outputs.contains(where: { $0.uid == pinned }) {
            target = pinned
        }
        activate(target)
    }

    func followSystem() {
        followSystemOutput = true
        PresetStore.followSystemOutput = true
        refreshDevices()
    }

    func pin(_ uid: String) {
        followSystemOutput = false
        PresetStore.followSystemOutput = false
        PresetStore.pinnedOutputUID = uid
        refreshDevices()
    }

    /// Loads the device's saved settings and restarts audio on it.
    private func activate(_ uid: String?) {
        guard uid != activeOutputUID else { return }
        engine.stop()
        activeOutputUID = uid

        let profile = uid.flatMap { profiles[$0] } ?? .default
        isLoadingProfile = true
        selectedPresetID = presets.contains { $0.id == profile.presetID } ? profile.presetID : EQPreset.flat.id
        tone = profile.tone
        isEnabled = profile.isEnabled
        isLoadingProfile = false

        lastError = nil
        if isEnabled { applyEngineState() }
    }

    private func saveProfile() {
        guard let uid = activeOutputUID else { return }
        profiles[uid] = DeviceProfile(isEnabled: isEnabled, presetID: selectedPresetID, tone: tone)
        PresetStore.saveProfiles(profiles)
    }

    /// Turns the switch off after an error without saving "off" for the
    /// device, so it is tried again next time.
    private func setEnabledWithoutSaving(_ value: Bool) {
        isLoadingProfile = true
        isEnabled = value
        isLoadingProfile = false
        if !value { engine.stop() }
    }

    // MARK: - Presets

    /// Adds a preset and selects it. If one with the same name and source is
    /// already saved, selects that instead of adding a duplicate.
    func addAndSelect(_ preset: EQPreset) {
        if let existing = presets.first(where: { $0.name == preset.name && $0.source == preset.source && $0.isUserPreset }) {
            selectedPresetID = existing.id
        } else {
            presets.append(preset)
            PresetStore.saveUserPresets(presets)
            selectedPresetID = preset.id
        }
        lastError = nil
    }

    func removeSelectedPreset() {
        guard selectedPreset.isUserPreset else { return }
        let id = selectedPresetID
        selectedPresetID = EQPreset.flat.id
        presets.removeAll { $0.id == id }
        PresetStore.saveUserPresets(presets)
    }

    /// Imports an AutoEQ ParametricEQ.txt from disk.
    func importPresetFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText]
        panel.allowsMultipleSelection = false
        panel.message = "Choose an AutoEQ ParametricEQ.txt file"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let name = url.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: " ParametricEQ", with: "")
            addAndSelect(try AutoEQParser.parse(text, name: name))
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Engine

    private func applyEngineState() {
        if isEnabled {
            do {
                try engine.start(output: activeOutput, preset: effectivePreset)
                lastError = nil
            } catch {
                lastError = error.localizedDescription
                setEnabledWithoutSaving(false)
            }
        } else {
            engine.stop()
        }
    }
}
