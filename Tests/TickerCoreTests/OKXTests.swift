import Foundation
import TickerCore

final class OKXTests {
    private let symbol = "SOXL-USDT-SWAP"
    private let minute = Date(timeIntervalSince1970: 1_795_220_760)

    func testPerpetualWatchlistAliasesDoNotChangeEquityMeaning() throws {
        XCTAssertEqual(try Watchlist.parse("SOXL,soxlusdt,SOXL-USDT-SWAP,btc-usdt-swap,nvidia"),
                       ["SOXL", "SOXL-USDT-SWAP", "BTC-USDT-SWAP", "NVDA"])
        XCTAssertEqual(try Watchlist.parse("AMD,NVDA"), ["AMD", "NVDA"])
        let maximum = String(repeating: "A", count: 22) + "-USDT-SWAP"
        XCTAssertEqual(try Watchlist.parse(maximum), [maximum])
        for bad in [String(repeating: "A", count: 23) + "-USDT-SWAP", "SOXL-USD-SWAP", "SOXL--USDT-SWAP"] {
            XCTAssertThrowsError(try Watchlist.parse(bad))
        }
    }

    func testTickPricePrecision() {
        XCTAssertEqual(Instrument.tickDigits("0.0001"), 4)
        XCTAssertEqual(Instrument.tickDigits("0.0100"), 2)
        XCTAssertEqual(Instrument.tickDigits("1"), 0)
        XCTAssertEqual(Instrument.tickDigits("0"), nil)
        let separator = Locale.current.decimalSeparator ?? "."
        XCTAssertEqual(Instrument.priceText(4.3034, digits: 4), "4" + separator + "3034")
        XCTAssertEqual(Instrument.priceText(4.3, digits: 4), "4" + separator + "3000")
        XCTAssertEqual(Instrument.priceText(4.3, digits: 2), "4" + separator + "30")
    }

    func testPerpetualDisplayCurrencyAndUTCPartition() {
        XCTAssertEqual(Instrument.isOKX(symbol), true)
        XCTAssertEqual(Instrument.isOKX("SOXL"), false)
        XCTAssertEqual(Instrument.displaySymbol(symbol), "SOXLUSDT")
        XCTAssertEqual(Instrument.displaySymbol("SOXL"), "SOXL")
        XCTAssertEqual(Instrument.currency(symbol), "USDT")
        XCTAssertEqual(Instrument.currency("SOXL"), "USD")
        XCTAssertEqual(Instrument.day(symbol, at: minute), "2026-11-21")
        XCTAssertEqual(Instrument.day("SOXL", at: minute), "2026-11-20")
        XCTAssertEqual(Instrument.timeZone(symbol).secondsFromGMT(for: minute), 0)
        XCTAssertEqual(TradingSession.perpetual.label, "永续")
    }

    func testObservedTickerHasMessageTimestamp() throws {
        let raw = try json(["code": "0", "data": [tickerRow()]])
        let ticker = try XCTUnwrap(OKXDecoder.ticker(raw, expectedSymbol: symbol))
        XCTAssertEqual(ticker.quote.price, 32.9)
        XCTAssertEqual(ticker.quote.timestamp.timeIntervalSince1970, 1_795_220_761.271, accuracy: 0.0001)
        XCTAssertEqual(ticker.quote.session, .perpetual)
        XCTAssertEqual(try XCTUnwrap(ticker.quote.changePercent), -25.750394944707743, accuracy: 0.000001)
        let snapshot = try XCTUnwrap(OKXDecoder.ticker(raw, expectedSymbol: symbol, source: .snapshot))
        XCTAssertEqual(snapshot.quote.source, .snapshot)
    }

    func testBidAskTickerUpdatesKeepLastPrice() throws {
        let first = try XCTUnwrap(OKXDecoder.ticker(json([
            "arg": ["channel": "tickers", "instId": symbol], "data": [tickerRow()]
        ]), expectedSymbol: symbol))
        var changed = tickerRow()
        changed["ts"] = "1795220765000"
        changed["bidPx"] = "32.89"
        let second = try XCTUnwrap(OKXDecoder.ticker(json([
            "arg": ["channel": "tickers", "instId": symbol], "data": [changed]
        ]), expectedSymbol: symbol))
        XCTAssertEqual(first.quote.price, second.quote.price)
        XCTAssertEqual(second.quote.timestamp, minute.addingTimeInterval(5))
    }

    func testTickerRejectsProviderErrorsAndWrongInstrument() throws {
        XCTAssertThrowsError(try OKXDecoder.ticker(json(["code": "51001", "data": []]), expectedSymbol: symbol))
        XCTAssertThrowsError(try OKXDecoder.ticker(json(["event": "error", "code": "60018"]), expectedSymbol: symbol))
        let replacements: [[String: Any]] = [
            ["instId": "SOXL-USDT"], ["instType": "SPOT"], ["last": "NaN"],
            ["last": ""], ["last": -1], ["last": true], ["ts": "bad"], ["ts": "123"]
        ]
        for replacement in replacements {
            let row = tickerRow().merging(replacement) { _, new in new }
            XCTAssertThrowsError(try OKXDecoder.ticker(json(["code": "0", "data": [row]]), expectedSymbol: symbol))
        }
        var missingID = tickerRow()
        missingID.removeValue(forKey: "instId")
        XCTAssertThrowsError(try OKXDecoder.ticker(json(["code": "0", "data": [missingID]]), expectedSymbol: symbol))
        XCTAssertThrowsError(try OKXDecoder.ticker(json([
            "arg": ["channel": "tickers", "instId": "BTC-USDT-SWAP"], "data": [tickerRow()]
        ]), expectedSymbol: symbol))
        XCTAssertNil(try OKXDecoder.ticker(json([
            "event": "subscribe", "arg": ["channel": "tickers", "instId": symbol]
        ]), expectedSymbol: symbol))
    }

    private func tickerRow() -> [String: Any] {
        ["instType": "SWAP", "instId": symbol, "last": "32.9", "open24h": "44.31",
         "ts": "1795220761271", "sodUtc0": "33.1", "sodUtc8": "36.53"]
    }

    private func json(_ value: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: value) }
}
