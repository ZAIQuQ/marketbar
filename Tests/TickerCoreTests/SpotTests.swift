import Foundation
import TickerCore

final class SpotTests {
    private let symbol = "BTC-USDT"
    private let minute = Date(timeIntervalSince1970: 1_795_220_760)

    func testExplicitSpotAliasPreservesBareStockAndPerpetualSymbols() throws {
        XCTAssertEqual(try Watchlist.parse("BTC,btcusdt,BTC-USDT,BTC-USDT-SWAP,SOXL,SOXLUSDT,ETH-USDT"),
                       ["BTC", "BTC-USDT", "BTC-USDT-SWAP", "SOXL", "SOXL-USDT-SWAP", "ETH-USDT"])
        XCTAssertEqual(Instrument.isOKX("BTC"), false)
        XCTAssertEqual(Instrument.isOKXSpot(symbol), true)
        XCTAssertEqual(Instrument.isOKXPerpetual(symbol), false)
        XCTAssertEqual(Instrument.isOKXSpot("BTC-USDT-SWAP"), false)
        XCTAssertEqual(Instrument.isOKXPerpetual("BTC-USDT-SWAP"), true)
        XCTAssertEqual(Instrument.marketSession(symbol), .spot)
        XCTAssertEqual(Instrument.marketSession("BTC-USDT-SWAP"), .perpetual)
        XCTAssertEqual(Instrument.marketSession("BTC"), .unknown)
        XCTAssertEqual(Instrument.displaySymbol(symbol), "BTCUSDT")
        XCTAssertEqual(Instrument.currency(symbol), "USDT")
        XCTAssertEqual(Instrument.day(symbol, at: minute), "2026-11-21")
        XCTAssertEqual(Instrument.day("BTC", at: minute), "2026-11-20")
        XCTAssertEqual(TradingSession.spot.label, "现货")
        let maximum = String(repeating: "A", count: 27) + "-USDT"
        XCTAssertEqual(try Watchlist.parse(maximum), [maximum])
        for bad in [String(repeating: "A", count: 28) + "-USDT", "BTC--USDT", "-USDT", "BTC-USDT-SWAP-USDT"] {
            XCTAssertThrowsError(try Watchlist.parse(bad))
        }
    }

    func testSpotTickerValidatesSpotTypeAndCannotBecomePerpetual() throws {
        let row: [String: Any] = ["instType": "SPOT", "instId": symbol, "last": "90000",
                                  "open24h": "80000", "sodUtc0": "89000", "ts": "1795220761271",
                                  "bidPx": "89999.9", "askPx": "90000.1"]
        let data = try json(["code": "0", "data": [row]])
        let value = try XCTUnwrap(OKXDecoder.ticker(data, expectedSymbol: symbol))
        XCTAssertEqual(value.quote.session, .spot)
        XCTAssertEqual(value.quote.price, 90000)
        XCTAssertEqual(value.quote.changePercent, 12.5)
        XCTAssertThrowsError(try OKXDecoder.ticker(data, expectedSymbol: "BTC-USDT-SWAP"))
        let wrongType = row.merging(["instType": "SWAP"]) { _, new in new }
        XCTAssertThrowsError(try OKXDecoder.ticker(json(["code": "0", "data": [wrongType]]), expectedSymbol: symbol))
        XCTAssertThrowsError(try OKXDecoder.ticker(json([
            "arg": ["channel": "tickers", "instId": "BTC-USDT-SWAP"], "data": [row]
        ]), expectedSymbol: symbol))
    }

    private func json(_ object: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: object) }
}
