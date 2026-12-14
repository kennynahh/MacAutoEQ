import Foundation
import CoreAudio
import os

/// Real engine. For the chosen output device it:
/// 1. creates a global process tap (every app except this one) scoped to that
///    device, muted while tapped, so the original sound stops;
/// 2. wraps the device and the tap in a private aggregate device;
/// 3. in the aggregate's IOProc, reads the tapped audio, runs preamp + AutoEQ
///    filters, and writes the result to the device's output.
final class TapEQEngine: EQEngine {
    var onFailure: ((String) -> Void)?

    private let log = Logger(subsystem: "MenuBarEQ", category: "engine")
    private let processor = EQProcessor()
    private let ioQueue = DispatchQueue(label: "MenuBarEQ.io", qos: .userInteractive)

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var sampleRate = 48_000.0
    private var currentPreset: EQPreset = .flat
    private var currentOutput: AudioDevice?
    private var listeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    private(set) var isRunning = false

    func start(output: AudioDevice?, preset: EQPreset) throws {
        stop()
        guard let output else { throw EngineError.noOutput }
        currentOutput = output
        currentPreset = preset
        do {
            try build(output: output)
            isRunning = true
            watch(device: output.id)
            log.info("started on \(output.name, privacy: .public) at \(self.sampleRate) Hz")
        } catch {
            teardown()
            throw error
        }
    }

    func update(preset: EQPreset) {
        currentPreset = preset
        processor.configure(preset: preset, sampleRate: sampleRate)
    }

    func stop() {
        removeListeners()
        teardown()
        if isRunning { log.info("stopped") }
        isRunning = false
    }

    // MARK: - Setup

    private func build(output: AudioDevice) throws {
        // 1. Tap everything headed for this device, except our own output.
        let ownProcess = try AudioHW.ownProcessObject()
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [ownProcess])
        description.uuid = UUID()
        description.name = "MenuBarEQ tap"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        description.deviceUID = output.uid

        try check(AudioHardwareCreateProcessTap(description, &tapID), "Creating the audio tap")
        let format = try AudioHW.tapFormat(tapID)
        guard format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32
        else { throw EngineError.unsupportedFormat }
        if format.mSampleRate > 0 {
            sampleRate = format.mSampleRate
        } else {
            sampleRate = try AudioHW.nominalSampleRate(output.id)
        }

        // 2. Aggregate device: the real output plus the tap as input.
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "MenuBarEQ",
            kAudioAggregateDeviceUIDKey: "MenuBarEQ-\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: output.uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output.uid]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID),
                  "Creating the aggregate device")

        processor.configure(preset: currentPreset, sampleRate: sampleRate)

        // GUESS (test on AirPods): the aggregate lists the real device's input
        // streams (e.g. a headset mic) before the tap's. Turn those off so the
        // mic never opens. The render code takes the tap from the end of the
        // input list, so it works whether or not this succeeds.
        let deviceInputStreams = AudioHW.streamCount(output.id, scope: kAudioObjectPropertyScopeInput)

        // 3. IOProc: tap in, EQ, device out.
        let processor = self.processor
        try check(AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, ioQueue) { _, input, _, output, _ in
            TapEQEngine.render(input: input, output: output, processor: processor)
        }, "Creating the audio callback")

        if let ioProcID {
            do {
                try AudioHW.disableInputStreams(firstCount: deviceInputStreams, device: aggregateID, ioProc: ioProcID)
            } catch {
                log.warning("could not disable device input streams: \(error.localizedDescription, privacy: .public)")
            }
        }

        // This is where macOS asks for "System Audio Recording" the first time.
        // NOTE: can block if another app (e.g. SoundSource) already taps this device.
        try check(AudioDeviceStart(aggregateID, ioProcID), "Starting audio")
    }

    private func teardown() {
        if aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, ioProcID)
            if let ioProcID { AudioDeviceDestroyIOProcID(aggregateID, ioProcID) }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
        }
        ioProcID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    // MARK: - Audio thread

    /// Real-time: no allocation, no locks that wait, no logging.
    private static func render(input: UnsafePointer<AudioBufferList>,
                               output: UnsafeMutablePointer<AudioBufferList>,
                               processor: EQProcessor) {
        let inBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outBuffers = UnsafeMutableAudioBufferListPointer(output)

        // Silence every output first; channels past the first two stay silent.
        for buffer in outBuffers {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }

        // The tap is the last input stream (after any of the device's own
        // inputs). It is stereo: one interleaved buffer, or two mono buffers.
        var lastIndex = inBuffers.count - 1
        while lastIndex >= 0 && (inBuffers[lastIndex].mData == nil || inBuffers[lastIndex].mDataByteSize == 0) {
            lastIndex -= 1
        }
        guard lastIndex >= 0, let lastData = inBuffers[lastIndex].mData?.assumingMemoryBound(to: Float.self) else { return }

        let leftIn: UnsafeMutablePointer<Float>
        let rightIn: UnsafeMutablePointer<Float>
        let inStride: Int
        let tapFrames: Int
        let last = inBuffers[lastIndex]
        if last.mNumberChannels >= 2 {
            inStride = Int(last.mNumberChannels)
            leftIn = lastData
            rightIn = lastData + 1
            tapFrames = Int(last.mDataByteSize) / (MemoryLayout<Float>.size * inStride)
        } else {
            inStride = 1
            rightIn = lastData
            if lastIndex > 0, inBuffers[lastIndex - 1].mNumberChannels == 1,
               let prev = inBuffers[lastIndex - 1].mData?.assumingMemoryBound(to: Float.self) {
                leftIn = prev
            } else {
                leftIn = lastData
            }
            tapFrames = Int(last.mDataByteSize) / MemoryLayout<Float>.size
        }

        processor.beginBuffer()

        // Output may be one interleaved buffer or one buffer per channel.
        guard let first = outBuffers.first, let firstData = first.mData?.assumingMemoryBound(to: Float.self) else { return }
        let outChannels = Int(first.mNumberChannels)
        let outFrames = min(tapFrames, Int(first.mDataByteSize) / (MemoryLayout<Float>.size * max(outChannels, 1)))
        let rightBuffer: UnsafeMutablePointer<Float>? =
            outChannels == 1 && outBuffers.count > 1 ? outBuffers[1].mData?.assumingMemoryBound(to: Float.self) : nil

        for frame in 0..<outFrames {
            let outL = processor.process(leftIn[frame * inStride], channel: 0)
            let outR = processor.process(rightIn[frame * inStride], channel: 1)

            if outChannels >= 2 {
                firstData[frame * outChannels] = outL
                firstData[frame * outChannels + 1] = outR
            } else if let rightBuffer {
                firstData[frame] = outL
                rightBuffer[frame] = outR
            } else {
                firstData[frame] = (outL + outR) * 0.5   // mono device
            }
        }
    }

    // MARK: - Device changes

    /// Rebuild on sample-rate changes; stop if the device goes away.
    private func watch(device: AudioObjectID) {
        let rateAddress = AudioObjectPropertyAddress(kAudioDevicePropertyNominalSampleRate)
        let aliveAddress = AudioObjectPropertyAddress(kAudioDevicePropertyDeviceIsAlive)

        let onRate: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            // Hop once more so we never remove a listener from inside its own callback.
            DispatchQueue.main.async {
                guard let self, self.isRunning, let output = self.currentOutput,
                      let rate = try? AudioHW.nominalSampleRate(device), rate != self.sampleRate
                else { return }
                self.log.info("sample rate changed to \(rate), rebuilding")
                do { try self.start(output: output, preset: self.currentPreset) }
                catch { self.fail(error.localizedDescription) }
            }
        }
        let onAlive: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, self.isRunning else { return }
                let alive = (try? AudioHW.read(device, aliveAddress, initial: UInt32(0))) ?? 0
                if alive == 0 { self.fail("The output device was disconnected.") }
            }
        }

        for (address, block) in [(rateAddress, onRate), (aliveAddress, onAlive)] {
            var address = address
            if AudioObjectAddPropertyListenerBlock(device, &address, .main, block) == noErr {
                listeners.append((device, address, block))
            }
        }
    }

    private func removeListeners() {
        for (device, address, block) in listeners {
            var address = address
            AudioObjectRemovePropertyListenerBlock(device, &address, .main, block)
        }
        listeners.removeAll()
    }

    private func fail(_ message: String) {
        log.error("\(message, privacy: .public)")
        stop()
        onFailure?(message)
    }

    enum EngineError: LocalizedError {
        case noOutput, unsupportedFormat
        var errorDescription: String? {
            switch self {
            case .noOutput: return "Pick an output device first."
            case .unsupportedFormat: return "The tapped audio is in a format this app can't process yet."
            }
        }
    }

    deinit { stop() }
}
