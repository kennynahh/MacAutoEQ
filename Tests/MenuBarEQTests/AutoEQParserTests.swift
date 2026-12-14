import XCTest
@testable import MenuBarEQ

final class AutoEQParserTests: XCTestCase {
    func testParsesPreampAndFilters() throws {
        let text = """
        Preamp: -6.2 dB
        Filter 1: ON LSC Fc 105 Hz Gain 5.5 dB Q 0.70
        Filter 2: ON PK Fc 180 Hz Gain -3.0 dB Q 0.53
        Filter 3: OFF PK Fc 900 Hz Gain 1.0 dB Q 1.00
        Filter 4: ON HSC Fc 10000 Hz Gain -2.1 dB Q 0.70
        """
        let preset = try AutoEQParser.parse(text, name: "Test")
        XCTAssertEqual(preset.preamp, -6.2)
        XCTAssertEqual(preset.bands.count, 3)
        XCTAssertEqual(preset.bands[0], EQBand(type: .lowShelf, frequency: 105, gain: 5.5, q: 0.70))
        XCTAssertEqual(preset.bands[2].type, .highShelf)
    }

    func testRejectsNonAutoEQText() {
        XCTAssertThrowsError(try AutoEQParser.parse("hello world", name: "x"))
    }
}
