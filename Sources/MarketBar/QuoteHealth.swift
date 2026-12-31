import Foundation
import TickerCore

enum QuoteSignal: Int {
    case idle, poor, fair, good
}

struct QuoteHealth {
    let signal: QuoteSignal
    let detail: String

    static func assess(_ quote: PriceQuote?, at now: Date, closed: Bool, connected: Bool,
                       arrivalDelay: TimeInterval?, error: String?) -> QuoteHealth {
        if closed { return .init(signal: .idle, detail: "休市，显示上次报价") }
        guard let quote else {
            return .init(signal: error == nil ? .idle : .poor, detail: error ?? "等待首次报价")
        }
        let age = max(0, now.timeIntervalSince(quote.timestamp))
        let ageText = "距上次报价 \(Int(age)) 秒"
        let continuous = Instrument.isOKX(quote.symbol)
        if age >= 60 || (continuous && age >= 15) {
            return .init(signal: .poor, detail: ageText + "，请留意报价时间")
        }
        if quote.source == .snapshot {
            return .init(signal: .fair, detail: "备用快照，" + ageText)
        }
        guard connected else { return .init(signal: .poor, detail: "推送未连接，" + ageText) }
        if let error { return .init(signal: .fair, detail: error) }
        if continuous && age >= 4 {
            return .init(signal: .fair, detail: ageText + "，等待新报价")
        }
        guard let delay = arrivalDelay, delay >= 0 else {
            return .init(signal: .idle, detail: "暂时无法估计报价延迟")
        }
        let detail = "行情时间至本机接收约 \(Int((delay * 1000).rounded())) 毫秒"
        return .init(signal: delay >= 3 ? .poor : delay >= 1 ? .fair : .good, detail: detail)
    }
}

struct StreamRecovery {
    private var retryAfter = Date.distantPast
    mutating func needsRestart(previous: PriceQuote?, snapshot: PriceQuote, received: Date) -> Bool {
        guard let previous, previous.symbol == snapshot.symbol, Instrument.isOKX(snapshot.symbol),
              snapshot.source == .snapshot, received >= retryAfter,
              received.timeIntervalSince(previous.timestamp) >= 4,
              snapshot.timestamp.timeIntervalSince(previous.timestamp) >= 2,
              (0..<4).contains(received.timeIntervalSince(snapshot.timestamp)) else { return false }
        retryAfter = received.addingTimeInterval(30)
        return true
    }
}
