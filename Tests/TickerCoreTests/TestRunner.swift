import TickerCore
import Foundation
import Darwin

// Small dependency-free test runner: usable with Apple's Command Line Tools,
// which does not ship XCTest. Failures always produce a nonzero exit status.
private var failureCount = 0

private func fail(_ message: String, file: StaticString, line: UInt) {
    failureCount += 1
    print("FAIL \(file):\(line): \(message)")
}

func XCTAssertEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "",
                                  file: StaticString = #filePath, line: UInt = #line) {
    if actual != expected { fail("\(actual) != \(expected) \(message)", file: file, line: line) }
}

func XCTAssertEqual(_ actual: Double, _ expected: Double, accuracy: Double,
                    file: StaticString = #filePath, line: UInt = #line) {
    if !actual.isFinite || abs(actual - expected) > accuracy {
        fail("\(actual) != \(expected) within \(accuracy)", file: file, line: line)
    }
}

func XCTAssertNil<T>(_ value: T?, file: StaticString = #filePath, line: UInt = #line) {
    if value != nil { fail("Expected nil", file: file, line: line) }
}

func XCTAssertThrowsError<T>(_ expression: @autoclosure () throws -> T, _ message: String = "",
                            file: StaticString = #filePath, line: UInt = #line) {
    do {
        _ = try expression()
        fail("Expected error \(message)", file: file, line: line)
    } catch { }
}

private struct UnwrapError: Error {}
func XCTUnwrap<T>(_ value: T?, file: StaticString = #filePath, line: UInt = #line) throws -> T {
    guard let value else {
        fail("Expected non-nil value", file: file, line: line)
        throw UnwrapError()
    }
    return value
}

@main
struct CoreTestRunner {
    static func main() {
        let marketHours = EquityHoursTests()
        let decoder = YahooDecoderTests()
        let watchlist = WatchlistTests()
        let okx = OKXTests()
        let spot = SpotTests()
        let tests: [(String, () throws -> Void)] = [
            ("short labels preserve feed identity", {
                let ids = try Watchlist.parse("AMD,ANT,BTCUSDT,BTWUSDT,SOXLUSDT,ETH-USDT-SWAP")
                XCTAssertEqual(ids[3], "BTW-USDT-SWAP")
                XCTAssertEqual(Instrument.menuLabels(ids), ["AMD","ANT","BTC","BTW","SOXL","ETH"])
                XCTAssertEqual(Instrument.menuLabels(["BTC","BTC-USDT","BTC-USDT-SWAP"]), ["BTC","BTC·S","BTC·P"])
                XCTAssertEqual(Instrument.menuLabels(["SOXL","SOXL-USDT-SWAP"]), ["SOXL","SOXL·P"])
            }),
            ("menu overflow keeps complete prices", {
                let parts = ["BTW 4.3000", "ANT 123.45", "BTC 90000.00"]
                XCTAssertEqual(Instrument.menuTitle(parts) { $0.count < 20 }, "BTW 4.3000  +2")
                XCTAssertEqual(Instrument.menuTitle(parts) { _ in true }, parts.joined(separator: "  "))
                XCTAssertEqual(Instrument.menuTitle([]) { _ in true }, "MarketBar")
            }),
            ("equity extended hours and DST", marketHours.testExtendedHoursBoundariesAndDST),
            ("weekend visibility keeps perpetuals", marketHours.testWeekendDoesNotHidePerpetuals),
            ("fresh trading schedule and stale fallback", marketHours.testFreshScheduleAndStaleFallback),
            ("observed premarket stream", decoder.testObservedPremarketFrameAndJSONEnvelope),
            ("stream session flags", decoder.testPremarketRegularAndPostmarketFlags),
            ("unknown protobuf fields and heartbeats", decoder.testUnknownFieldsAreSkippedAndHeartbeatIgnored),
            ("malformed and truncated frames", decoder.testMalformedAndTruncatedFramesThrowWithoutTrapping),
            ("premarket snapshot overrides prior regular quote", decoder.testSnapshotChoosesNewerPremarketBarOverYesterdayRegularQuote),
            ("postmarket snapshot reference", decoder.testSnapshotChoosesPostmarketAndUsesRegularReference),
            ("regular metadata session stays regular", decoder.testRegularMetadataNeverAcquiresCurrentExtendedSession),
            ("sparse bars and unequal lengths", decoder.testSparseUnsortedBarsAndUnequalLengths),
            ("provider early-close schedule", decoder.testProviderTradingPeriodsHandleEarlyClose),
            ("prior early-close uncertainty", decoder.testPriorEarlyCloseIsUnknownWhenOnlyNextDayScheduleExists),
            ("New York DST and boundaries", decoder.testNewYorkDSTAndExactBoundaries),
            ("invalid charts and symbol mismatch", decoder.testInvalidChartAndSymbolMismatchFailClosed),
            ("watchlist aliases and deduplication", watchlist.testNormalizesAliasesAndDeduplicatesInOrder),
            ("watchlist invalid input", watchlist.testRejectsEmptyInvalidAndOversizedLists),
            ("OKX explicit perpetual symbols and alias", okx.testPerpetualWatchlistAliasesDoNotChangeEquityMeaning),
            ("OKX tick price precision", okx.testTickPricePrecision),
            ("OKX display units and UTC partition", okx.testPerpetualDisplayCurrencyAndUTCPartition),
            ("OKX observed ticker timestamp", okx.testObservedTickerHasMessageTimestamp),
            ("OKX bid update preserves last price", okx.testBidAskTickerUpdatesKeepLastPrice),
            ("OKX errors and instrument mismatches", okx.testTickerRejectsProviderErrorsAndWrongInstrument),
            ("spot aliases preserve stocks and perpetuals", spot.testExplicitSpotAliasPreservesBareStockAndPerpetualSymbols),
            ("spot ticker rejects contract mismatches", spot.testSpotTickerValidatesSpotTypeAndCannotBecomePerpetual),
        ]
        for (name, test) in tests {
            let before = failureCount
            do { try test() }
            catch { fail("\(name): \(error)", file: #filePath, line: #line) }
            if failureCount == before { print("PASS \(name)") }
        }
        print("\(tests.count) checks; \(failureCount) failure(s)")
        if failureCount > 0 { exit(1) }
    }
}
