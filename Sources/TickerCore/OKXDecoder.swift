import Foundation
import CoreFoundation

public struct OKXTicker {
    public let quote: PriceQuote
    public let bid: Double?
    public let ask: Double?

    public init(quote: PriceQuote, bid: Double? = nil, ask: Double? = nil) {
        self.quote = quote
        self.bid = bid
        self.ask = ask
    }
}

/// Parses public OKX spot/perpetual data.
public enum OKXDecoder {
    public static func ticker(_ data: Data, expectedSymbol: String,
                              source: QuoteSource = .stream) throws -> OKXTicker? {
        let root = try envelope(data, expectedSymbol: expectedSymbol, channels: ["tickers"])
        guard root["event"] == nil else { return nil }
        guard let rows = root["data"] as? [[String: Any]] else { throw QuoteError.malformedData }
        var latest: OKXTicker?
        for row in rows {
            // REST ticker payloads must name their own instrument. Never attach
            // a price to the requested symbol solely because a request used it.
            try identity(row, expectedSymbol: expectedSymbol, requireID: true)
            guard let price = positive(row["last"]), let timestamp = timestamp(row["ts"]) else {
                throw QuoteError.malformedData
            }
            let change = positive(row["open24h"]).flatMap { reference -> Double? in
                let value = (price / reference - 1) * 100
                return value.isFinite ? value : nil
            }
            let quote = PriceQuote(symbol: expectedSymbol, price: price, timestamp: timestamp,
                                   session: Instrument.marketSession(expectedSymbol), source: source,
                                   changePercent: change)
            if latest == nil || timestamp >= latest!.quote.timestamp {
                latest = OKXTicker(quote: quote,
                                   bid: positive(row["bidPx"]), ask: positive(row["askPx"]))
            }
        }
        return latest
    }

    private static func envelope(_ data: Data, expectedSymbol: String,
                                 channels: Set<String>) throws -> [String: Any] {
        guard Instrument.isOKX(expectedSymbol), expectedSymbol == expectedSymbol.uppercased(),
              data.count <= 16_777_216,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw QuoteError.malformedData
        }
        if root["event"] as? String == "error" { throw QuoteError.providerError }
        if let code = root["code"] {
            guard let value = code as? String, value == "0" else { throw QuoteError.providerError }
        }
        if let argument = root["arg"] {
            guard let arg = argument as? [String: Any], let channel = arg["channel"] as? String,
                  channels.contains(channel) else { throw QuoteError.malformedData }
            try identity(arg, expectedSymbol: expectedSymbol, requireID: true)
        } else {
            guard root["code"] as? String == "0" else { throw QuoteError.malformedData }
        }
        if let event = root["event"] as? String,
           event != "subscribe" && event != "unsubscribe" { throw QuoteError.malformedData }
        return root
    }

    private static func identity(_ fields: [String: Any], expectedSymbol: String,
                                 requireID: Bool) throws {
        if let value = fields["instId"] {
            guard let symbol = value as? String, symbol == expectedSymbol else { throw QuoteError.unexpectedSymbol }
        } else if requireID { throw QuoteError.unexpectedSymbol }
        if let value = fields["instType"] {
            let expectedType = Instrument.isOKXSpot(expectedSymbol) ? "SPOT" : "SWAP"
            guard let type = value as? String, type == expectedType else { throw QuoteError.unexpectedSymbol }
        }
    }

    private static func number(_ value: Any?) -> Double? {
        if let value = value as? String {
            guard !value.isEmpty, let number = Double(value), number.isFinite else { return nil }
            return number
        }
        guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
              value.doubleValue.isFinite else { return nil }
        return value.doubleValue
    }

    private static func positive(_ value: Any?) -> Double? {
        guard let number = number(value), number > 0 else { return nil }
        return number
    }

    private static func timestamp(_ value: Any?) -> Date? {
        guard let milliseconds = number(value), milliseconds.rounded(.towardZero) == milliseconds else { return nil }
        let date = Date(timeIntervalSince1970: milliseconds / 1_000)
        return validDate(date) ? date : nil
    }

    private static func validDate(_ date: Date) -> Bool {
        date.timeIntervalSince1970.isFinite && (946_684_800..<4_102_444_800).contains(date.timeIntervalSince1970)
    }
}
