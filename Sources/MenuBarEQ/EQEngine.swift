import Foundation
import os

/// What the UI needs from the audio side. EQ applies to everything that plays
/// on the chosen output device. The real version will capture that audio
/// (a global Core Audio process tap on macOS 14.2+, or a virtual device),
/// run it through biquad filters (e.g. AVAudioUnitEQ), and play it back out.
protocol EQEngine: AnyObject {
    /// Called on the main thread when the engine stops by itself (device unplugged, error).
    var onFailure: ((String) -> Void)? { get set }

    func start(output: AudioDevice?, preset: EQPreset) throws
    func update(preset: EQPreset)
    func stop()
}

/// Logs what it would do and touches no audio. Handy for UI work and previews.
/// Watch it with: log stream --predicate 'subsystem == "MenuBarEQ"'
final class StubEQEngine: EQEngine {
    var onFailure: ((String) -> Void)?
    private let log = Logger(subsystem: "MenuBarEQ", category: "stub-engine")
    private(set) var isRunning = false

    func start(output: AudioDevice?, preset: EQPreset) throws {
        isRunning = true
        log.info("start output=\(output?.name ?? "default", privacy: .public) preset=\(preset.name, privacy: .public) bands=\(preset.bands.count)")
    }

    func update(preset: EQPreset) {
        guard isRunning else { return }
        log.info("update preset=\(preset.name, privacy: .public) preamp=\(preset.preamp) bands=\(preset.bands.count)")
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        log.info("stop")
    }
}
