import XCTest
@testable import AutoEQImporter

// Real file: results/oratory1990/over-ear/Sennheiser HD 650/Sennheiser HD 650 ParametricEQ.txt
// (fetched 2026-12-14).
private let hd650Parametric = """
Preamp: -6.1 dB
Filter 1: ON LSC Fc 105 Hz Gain 6.4 dB Q 0.70
Filter 2: ON PK Fc 8800 Hz Gain 5.1 dB Q 1.42
Filter 3: ON PK Fc 118 Hz Gain -3.1 dB Q 0.50
Filter 4: ON PK Fc 37 Hz Gain 0.7 dB Q 3.96
Filter 5: ON PK Fc 3169 Hz Gain -1.7 dB Q 3.89
Filter 6: ON HSC Fc 10000 Hz Gain -2.1 dB Q 0.70
Filter 7: ON PK Fc 1227 Hz Gain -1.2 dB Q 2.53
Filter 8: ON PK Fc 2055 Hz Gain 1.2 dB Q 3.23
Filter 9: ON PK Fc 587 Hz Gain 0.4 dB Q 1.19
Filter 10: ON PK Fc 5332 Hz Gain -1.1 dB Q 5.75

"""

// Lines copied from results/INDEX.md, including one with unescaped parentheses in the path.
private let indexSample = """
# Index
This is a list of all equalization profiles. Target is in parentheses if there are results with multiple targets
from the same source.

- [1MORE Aero (ANC Off)](./HypetheSonics/GRAS%20RA0045%20in-ear/1MORE%20Aero%20(ANC%20Off)) by HypetheSonics on GRAS RA0045
- [Sennheiser HD 650](./crinacle/GRAS%2043AG-7%20over-ear/Sennheiser%20HD%20650) by crinacle on GRAS 43AG-7
- [Sennheiser HD 650](./oratory1990/over-ear/Sennheiser%20HD%20650) by oratory1990
- [Sennheiser HD 650](./Kuulokenurkka/over-ear/Sennheiser%20HD%20650) by Kuulokenurkka
- [Sennheiser HD 6XX](./oratory1990/over-ear/Sennheiser%20HD%206XX) by oratory1990
- [Sennheiser HD 600](./oratory1990/over-ear/Sennheiser%20HD%20600) by oratory1990
"""

/// Serves canned responses keyed by absolute URL and records what was asked for.
private final class MockFetcher: HTTPFetching, @unchecked Sendable {
    var responses: [String: String]
    private(set) var requested: [String] = []

    init(_ responses: [String: String]) { self.responses = responses }

    func fetchData(from url: URL) async throws -> Data {
        requested.append(url.absoluteString)
        guard let body = responses[url.absoluteString] else {
            throw AutoEQClientError.httpStatus(404, url)
        }
        return Data(body.utf8)
    }
}

final class ParametricEQParserTests: XCTestCase {
    func testParsesAutoEQFile() throws {
        let preset = try ParametricEQParser.parse(hd650Parametric)
        XCTAssertEqual(preset.preamp, -6.1, accuracy: 1e-9)
        XCTAssertEqual(preset.bands.count, 10)
        XCTAssertEqual(preset.bands[0], FilterBand(type: .lowShelf, frequency: 105, gain: 6.4, q: 0.70))
        XCTAssertEqual(preset.bands[1], FilterBand(type: .peaking, frequency: 8800, gain: 5.1, q: 1.42))
        XCTAssertEqual(preset.bands[5], FilterBand(type: .highShelf, frequency: 10000, gain: -2.1, q: 0.70))
        XCTAssertTrue(preset.bands.allSatisfy(\.isEnabled))
    }

    func testHandlesCRLFOffFiltersAndLegacyShelves() throws {
        let text = "\u{FEFF}Preamp: -3 dB\r\nFilter 1: OFF PK Fc 1000 Hz Gain 2 dB Q 1\r\nFilter 2: ON LS Fc 80 Hz Gain 4 dB Q 0.7\r\nFilter 3: ON HP Fc 20 Hz\r\n"
        let preset = try ParametricEQParser.parse(text)
        XCTAssertEqual(preset.preamp, -3)
        XCTAssertFalse(preset.bands[0].isEnabled)
        XCTAssertEqual(preset.bands[1].type, .lowShelf)
        XCTAssertEqual(preset.bands[2], FilterBand(type: .highPass, frequency: 20, gain: 0, q: nil))
    }

    func testRejectsEmptyAndBadInput() {
        XCTAssertThrowsError(try ParametricEQParser.parse("Preamp: -1 dB\n")) {
            XCTAssertEqual($0 as? ParametricEQParseError, .noFilters)
        }
        XCTAssertThrowsError(try ParametricEQParser.parse("Filter 1: ON XYZ Fc 100 Hz Gain 1 dB Q 1")) {
            XCTAssertEqual($0 as? ParametricEQParseError, .unknownFilterType(lineNumber: 1, type: "XYZ"))
        }
        // A 404 page served as text should not parse into a preset.
        XCTAssertThrowsError(try ParametricEQParser.parse("404: Not Found"))
    }
}

final class AutoEQIndexTests: XCTestCase {
    func testParsesIndexLines() {
        let index = AutoEQIndex(markdown: indexSample)
        XCTAssertEqual(index.entries.count, 6)
        XCTAssertEqual(index.entries[0], AutoEQEntry(
            name: "1MORE Aero (ANC Off)", source: "HypetheSonics", rig: "GRAS RA0045",
            path: "HypetheSonics/GRAS RA0045 in-ear/1MORE Aero (ANC Off)"))
        XCTAssertEqual(index.entries[2].source, "oratory1990")
        XCTAssertNil(index.entries[2].rig)
    }

    func testSearchIgnoresCaseAndSpacingAndRanksOratoryFirst() {
        let index = AutoEQIndex(markdown: indexSample)
        let results = index.search("hd650")
        XCTAssertEqual(results.map(\.source), ["oratory1990", "crinacle", "Kuulokenurkka"])
        XCTAssertEqual(index.search("sennheiser hd 6").count, 5)
        XCTAssertEqual(index.search("anc off").first?.name, "1MORE Aero (ANC Off)")
        XCTAssertTrue(index.search("   ").isEmpty)
    }
}

final class AutoEQClientTests: XCTestCase {
    let base = AutoEQClient.defaultBaseURL.absoluteString

    func testSearchThenDownloadPreset() async throws {
        let presetURL = base + "oratory1990/over-ear/Sennheiser%20HD%20650/Sennheiser%20HD%20650%20ParametricEQ.txt"
        let fetcher = MockFetcher([
            base + "INDEX.md": indexSample,
            presetURL: hd650Parametric,
        ])
        let client = AutoEQClient(fetcher: fetcher)

        let results = try await client.search("HD 650")
        let best = try XCTUnwrap(results.first)
        XCTAssertEqual(best.source, "oratory1990")

        let preset = try await client.parametricPreset(for: best)
        XCTAssertEqual(preset.bands.count, 10)

        // Index is cached: a second search must not refetch it.
        _ = try await client.search("HD 600")
        XCTAssertEqual(fetcher.requested, [base + "INDEX.md", presetURL])
    }

    func testURLEscapesParenthesesAndSpaces() throws {
        let client = AutoEQClient(fetcher: MockFetcher([:]))
        let entry = AutoEQEntry(name: "1MORE Aero (ANC Off)", source: "HypetheSonics", rig: "GRAS RA0045",
                                path: "HypetheSonics/GRAS RA0045 in-ear/1MORE Aero (ANC Off)")
        XCTAssertEqual(try client.parametricURL(for: entry).absoluteString,
                       base + "HypetheSonics/GRAS%20RA0045%20in-ear/1MORE%20Aero%20(ANC%20Off)/1MORE%20Aero%20(ANC%20Off)%20ParametricEQ.txt")
    }

    /// Hits the real AutoEQ repo. Skipped unless AUTOEQ_LIVE=1 is set.
    func testLiveDownload() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["AUTOEQ_LIVE"] == "1", "set AUTOEQ_LIVE=1 to run")
        let client = AutoEQClient()
        let results = try await client.search("Sennheiser HD 650")
        let entry = try XCTUnwrap(results.first)
        let preset = try await client.parametricPreset(for: entry)
        XCTAssertFalse(preset.bands.isEmpty)
        XCTAssertLessThanOrEqual(preset.preamp, 0)
    }
}
