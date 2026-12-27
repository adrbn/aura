import Testing
import Foundation
@testable import Aura

/// AutoEq's ParametricEQ.txt read into a curve, and the old five-band settings fitted to ten.
@Suite("AutoEq parser")
struct AutoEqParserTests {

    @Test func readsPreampAndFilters() throws {
        let text = """
        Preamp: -6.2 dB
        Filter 1: ON LSC Fc 105 Hz Gain -2.3 dB Q 0.70
        Filter 2: ON PK Fc 300 Hz Gain 1.5 dB Q 1.41
        Filter 3: OFF PK Fc 900 Hz Gain 4.0 dB Q 2.00
        Filter 4: ON HSC Fc 10000 Hz Gain 3.1 dB Q 0.70
        """
        let curve = try #require(AutoEqParser.parse(text))
        #expect(curve.preamp == -6.2)
        #expect(curve.bands.count == 3)
        #expect(curve.bands[0] == EQBand(kind: .lowShelf, frequency: 105, gain: -2.3, q: 0.7))
        #expect(curve.bands[1] == EQBand(kind: .peak, frequency: 300, gain: 1.5, q: 1.41))
        #expect(curve.bands[2].kind == .highShelf)
    }

    @Test func rejectsTextWithoutFilters() {
        #expect(AutoEqParser.parse("") == nil)
        #expect(AutoEqParser.parse("Preamp: -3 dB\nhello") == nil)
    }

    @Test func fitsTheOldFiveBandsOntoTen() {
        let fitted = EQCurve(legacyGains: [10, 7, 0, -1, -2])
        #expect(fitted.bands.count == 10)
        // The fitted curve sounds like the old one where its bands sit.
        let old = EQCurve(bands: zip([Float(60), 230, 910, 3600, 14000], [Float(10), 7, 0, -1, -2]).map {
            EQBand(kind: .peak, frequency: $0, gain: $1, q: 1)
        })
        for freq in [64.0, 250, 1000, 4000] {
            #expect(abs(fitted.responseDB(at: freq) - old.responseDB(at: freq)) < 0.5)
        }
        #expect(EQCurve(legacyGains: [0, 0, 0, 0, 0]) == .flat)
    }
}
