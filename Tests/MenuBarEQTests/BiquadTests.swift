import XCTest
@testable import MenuBarEQ

final class BiquadTests: XCTestCase {
    /// Gain of a biquad at frequency f, in dB.
    private func responseDB(_ c: BiquadCoefficients, at f: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * f / sampleRate
        func mag(_ a: Double, _ b: Double, _ c2: Double) -> Double {
            let re = a + b * cos(w) + c2 * cos(2 * w)
            let im = -(b * sin(w) + c2 * sin(2 * w))
            return sqrt(re * re + im * im)
        }
        return 20 * log10(mag(c.b0, c.b1, c.b2) / mag(1, c.a1, c.a2))
    }

    func testPeakingHitsGainAtCenter() {
        let c = BiquadCoefficients(band: EQBand(type: .peaking, frequency: 1000, gain: 6, q: 1.4), sampleRate: 48_000)
        XCTAssertEqual(responseDB(c, at: 1000, sampleRate: 48_000), 6, accuracy: 0.01)
        XCTAssertEqual(responseDB(c, at: 20, sampleRate: 48_000), 0, accuracy: 0.1)
    }

    func testShelves() {
        let low = BiquadCoefficients(band: EQBand(type: .lowShelf, frequency: 105, gain: 5.5, q: 0.7), sampleRate: 48_000)
        XCTAssertEqual(responseDB(low, at: 10, sampleRate: 48_000), 5.5, accuracy: 0.2)
        XCTAssertEqual(responseDB(low, at: 10_000, sampleRate: 48_000), 0, accuracy: 0.1)

        let high = BiquadCoefficients(band: EQBand(type: .highShelf, frequency: 10_000, gain: -3, q: 0.7), sampleRate: 48_000)
        XCTAssertEqual(responseDB(high, at: 20_000, sampleRate: 48_000), -3, accuracy: 0.3)
        XCTAssertEqual(responseDB(high, at: 100, sampleRate: 48_000), 0, accuracy: 0.1)
    }

    func testProcessorAppliesPreamp() {
        let p = EQProcessor()
        p.configure(preset: EQPreset(name: "t", preamp: -6.0206, bands: [], origin: .builtIn), sampleRate: 48_000)
        p.beginBuffer()
        XCTAssertEqual(p.process(0.5, channel: 0), 0.25, accuracy: 0.001)
    }
}
