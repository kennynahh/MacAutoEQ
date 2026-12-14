import Foundation
import os

/// Normalized biquad coefficients (a0 == 1), Audio EQ Cookbook (R. Bristow-Johnson).
struct BiquadCoefficients {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0

    init() {}

    init(band: EQBand, sampleRate: Double) {
        let f = min(max(band.frequency, 10), sampleRate * 0.45)
        let q = max(band.q, 0.05)
        let A = pow(10, band.gain / 40)
        let w0 = 2 * Double.pi * f / sampleRate
        let cosw = cos(w0)
        let alpha = sin(w0) / (2 * q)
        let sqrtA2alpha = 2 * sqrt(A) * alpha

        var b0, b1, b2, a0, a1, a2: Double
        switch band.type {
        case .peaking:
            b0 = 1 + alpha * A
            b1 = -2 * cosw
            b2 = 1 - alpha * A
            a0 = 1 + alpha / A
            a1 = -2 * cosw
            a2 = 1 - alpha / A
        case .lowShelf:
            b0 = A * ((A + 1) - (A - 1) * cosw + sqrtA2alpha)
            b1 = 2 * A * ((A - 1) - (A + 1) * cosw)
            b2 = A * ((A + 1) - (A - 1) * cosw - sqrtA2alpha)
            a0 = (A + 1) + (A - 1) * cosw + sqrtA2alpha
            a1 = -2 * ((A - 1) + (A + 1) * cosw)
            a2 = (A + 1) + (A - 1) * cosw - sqrtA2alpha
        case .highShelf:
            b0 = A * ((A + 1) + (A - 1) * cosw + sqrtA2alpha)
            b1 = -2 * A * ((A - 1) + (A + 1) * cosw)
            b2 = A * ((A + 1) + (A - 1) * cosw - sqrtA2alpha)
            a0 = (A + 1) - (A - 1) * cosw + sqrtA2alpha
            a1 = 2 * ((A - 1) - (A + 1) * cosw)
            a2 = (A + 1) - (A - 1) * cosw - sqrtA2alpha
        }
        self.b0 = b0 / a0
        self.b1 = b1 / a0
        self.b2 = b2 / a0
        self.a1 = a1 / a0
        self.a2 = a2 / a0
    }
}

/// Stereo preamp + biquad cascade that is safe to run on the audio thread:
/// no allocation and no blocking there. The UI thread hands over new settings
/// with a try-lock; if the audio thread can't get the lock it keeps the old
/// settings for one more buffer.
final class EQProcessor: @unchecked Sendable {
    static let maxBands = 32
    static let channels = 2

    private let lock: UnsafeMutablePointer<os_unfair_lock>

    // Owned by the audio thread.
    private let active: UnsafeMutablePointer<BiquadCoefficients>
    private var activeCount = 0
    private var activeGain = 1.0
    /// Transposed direct form II state: [band][channel][z1, z2]
    private let state: UnsafeMutablePointer<Double>

    // Written by the UI thread under `lock`.
    private let pending: UnsafeMutablePointer<BiquadCoefficients>
    private var pendingCount = 0
    private var pendingGain = 1.0
    private var hasPending = false

    init() {
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        active = .allocate(capacity: Self.maxBands)
        active.initialize(repeating: BiquadCoefficients(), count: Self.maxBands)
        pending = .allocate(capacity: Self.maxBands)
        pending.initialize(repeating: BiquadCoefficients(), count: Self.maxBands)
        state = .allocate(capacity: Self.maxBands * Self.channels * 2)
        state.initialize(repeating: 0, count: Self.maxBands * Self.channels * 2)
    }

    deinit {
        lock.deallocate()
        active.deallocate()
        pending.deallocate()
        state.deallocate()
    }

    /// Call from any thread except the audio thread.
    func configure(preset: EQPreset, sampleRate: Double) {
        let bands = preset.bands.prefix(Self.maxBands)
        os_unfair_lock_lock(lock)
        for (i, band) in bands.enumerated() {
            pending[i] = BiquadCoefficients(band: band, sampleRate: sampleRate)
        }
        pendingCount = bands.count
        pendingGain = pow(10, preset.preamp / 20)
        hasPending = true
        os_unfair_lock_unlock(lock)
    }

    /// Audio thread only. Picks up new settings if any are waiting.
    @inline(__always)
    func beginBuffer() {
        guard os_unfair_lock_trylock(lock) else { return }
        if hasPending {
            if pendingCount != activeCount {
                state.update(repeating: 0, count: Self.maxBands * Self.channels * 2)
            }
            active.update(from: pending, count: pendingCount)
            activeCount = pendingCount
            activeGain = pendingGain
            hasPending = false
        }
        os_unfair_lock_unlock(lock)
    }

    /// Audio thread only. `channel` is 0 (left) or 1 (right).
    @inline(__always)
    func process(_ input: Float, channel: Int) -> Float {
        var x = Double(input) * activeGain
        var s = state + channel * 2
        for i in 0..<activeCount {
            let c = active[i]
            let y = c.b0 * x + s[0]
            s[0] = c.b1 * x - c.a1 * y + s[1]
            s[1] = c.b2 * x - c.a2 * y
            x = y
            s += Self.channels * 2
        }
        // Hard limit as a last resort. AutoEQ's preamp should already prevent clipping.
        return Float(min(max(x, -1), 1))
    }
}
