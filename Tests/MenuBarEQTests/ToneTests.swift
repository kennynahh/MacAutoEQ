import XCTest
@testable import MenuBarEQ

final class ToneTests: XCTestCase {
    func testStacksAfterPresetWithHeadroom() {
        var tone = ToneSettings()
        tone.low.gain = 4
        tone.high.gain = -2
        let preset = EQPreset.bassBoost.stacked(with: tone)
        XCTAssertEqual(preset.bands.count, EQPreset.bassBoost.bands.count + 3)
        XCTAssertEqual(preset.bands.last?.type, .highShelf)
        XCTAssertEqual(preset.preamp, EQPreset.bassBoost.preamp - 4)
    }

    func testOffKeepsBandCountButZeroGain() {
        var tone = ToneSettings()
        tone.mid.gain = 6
        tone.isEnabled = false
        XCTAssertEqual(tone.bands.count, 3)
        XCTAssertTrue(tone.bands.allSatisfy { $0.gain == 0 })
        XCTAssertEqual(tone.headroom, 0)
    }
}
