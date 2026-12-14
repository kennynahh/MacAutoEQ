import Foundation
import CoreAudio

struct CoreAudioError: LocalizedError {
    let operation: String
    let status: OSStatus

    var errorDescription: String? {
        "\(operation) failed (\(CoreAudioError.describe(status)))"
    }

    /// Core Audio errors are often four-character codes like 'who?'.
    static func describe(_ status: OSStatus) -> String {
        let bytes = withUnsafeBytes(of: UInt32(bitPattern: status).bigEndian) { Array($0) }
        if bytes.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) {
            return "'" + String(decoding: bytes, as: UTF8.self) + "'"
        }
        return String(status)
    }
}

@discardableResult
func check(_ status: OSStatus, _ operation: @autoclosure () -> String) throws -> OSStatus {
    guard status == noErr else { throw CoreAudioError(operation: operation(), status: status) }
    return status
}

extension AudioObjectPropertyAddress {
    init(_ selector: AudioObjectPropertySelector,
         _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) {
        self.init(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}

enum AudioHW {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    /// Reads a fixed-size property value.
    static func read<T>(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, initial: T) throws -> T {
        var address = address
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        try check(AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value),
                  "Reading property \(CoreAudioError.describe(OSStatus(bitPattern: address.mSelector)))")
        return value
    }

    /// The audio process object for this app, so the tap can leave our own output alone.
    static func ownProcessObject() throws -> AudioObjectID {
        var address = AudioObjectPropertyAddress(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = ProcessInfo.processInfo.processIdentifier
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        try check(AudioObjectGetPropertyData(system, &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object),
                  "Finding this app's audio process")
        return object
    }

    static func tapFormat(_ tap: AudioObjectID) throws -> AudioStreamBasicDescription {
        try read(tap, AudioObjectPropertyAddress(kAudioTapPropertyFormat), initial: AudioStreamBasicDescription())
    }

    static func nominalSampleRate(_ device: AudioObjectID) throws -> Double {
        try read(device, AudioObjectPropertyAddress(kAudioDevicePropertyNominalSampleRate), initial: Float64(0))
    }

    static func streamCount(_ device: AudioObjectID, scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(kAudioDevicePropertyStreams, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr else { return 0 }
        return Int(size) / MemoryLayout<AudioStreamID>.size
    }

    static func deviceID(forUID uid: String) -> AudioObjectID? {
        AudioDevices.outputDevices().first { $0.uid == uid }?.id
    }

    /// Turns off the first `count` input streams for one IOProc, so the
    /// aggregate device does not open the headphones' microphone (which would
    /// also drop Bluetooth headphones into low-quality call mode).
    static func disableInputStreams(firstCount count: Int, device: AudioObjectID, ioProc: AudioDeviceIOProcID) throws {
        guard count > 0 else { return }
        var address = AudioObjectPropertyAddress(kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size), "Reading stream usage size")

        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioHardwareIOProcStreamUsage>.alignment)
        defer { raw.deallocate() }
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: Int(size))

        let usage = raw.assumingMemoryBound(to: AudioHardwareIOProcStreamUsage.self)
        usage.pointee.mIOProc = unsafeBitCast(ioProc, to: UnsafeMutableRawPointer.self)
        try check(AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw), "Reading stream usage")

        let flagsOffset = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn)!
        let flags = (raw + flagsOffset).assumingMemoryBound(to: UInt32.self)
        let streams = Int(usage.pointee.mNumberStreams)
        for i in 0..<streams {
            flags[i] = i < count ? 0 : 1
        }
        try check(AudioObjectSetPropertyData(device, &address, 0, nil, size, raw), "Setting stream usage")
    }
}
