import AppKit
import TickerCore

@main
enum MarketBar {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--self-test") {
            let suite = "MarketBar.Tests." + UUID().uuidString
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let store = MarketStore(defaults: defaults)
            let id = "BTW-USDT-SWAP"
            store.setSymbols(["AMD", id, "ANT"])
            store.setSelectedForMenu(id, selected: false)
            store.setSelectedForMenu(id, selected: true)
            let restored = MarketStore(defaults: defaults)
            precondition(restored.symbols == ["AMD", id, "ANT"])
            precondition(restored.menuSymbols(at: Date()).contains(id))
            precondition(restored.priceDigits(id) == 4)
            let now = Date()
            let quote = PriceQuote(symbol: id, price: 4.3, timestamp: now, session: .perpetual, source: .stream)
            var updates = 0
            restored.menuChanged = { value, _ in
                if value != nil { updates += 1 }
            }
            precondition(restored.ingest(quote, received: now))
            precondition(updates == 1)
            precondition(restored.recoveryCandidates(at: now.addingTimeInterval(3.9)).isEmpty)
            precondition(restored.recoveryCandidates(at: now.addingTimeInterval(4)) == [id])
            restored.setSelectedForMenu(id, selected: false)
            precondition(restored.recoveryCandidates(at: now.addingTimeInterval(10)).isEmpty)
            restored.setSelectedForMenu(id, selected: true)
            let next = PriceQuote(symbol: id, price: 4.31, timestamp: now.addingTimeInterval(1), session: .perpetual, source: .stream)
            precondition(restored.ingest(next, received: next.timestamp))
            precondition(updates == 2)
            let stale = PriceQuote(symbol: id, price: 5, timestamp: next.timestamp, session: .perpetual, source: .snapshot)
            precondition(!restored.ingest(stale, received: next.timestamp))
            precondition(!restored.ingest(quote, received: next.timestamp))
            precondition(updates == 2 && restored.quotes[id] == next)
            print("PASS synchronous menu updates, recovery threshold, pin filtering")
            let plain = "TEST " + restored.displayPrice(next)
            precondition(restored.menuPart(id, label: "TEST") == plain)
            let later = next.timestamp.addingTimeInterval(9)
            let backup = PriceQuote(symbol: id, price: next.price, timestamp: later, session: next.session, source: .snapshot)
            precondition(restored.ingest(backup, received: later))
            precondition(restored.menuPart(id, label: "TEST") == plain && updates == 2)
            func signal(_ q: PriceQuote, age: Double, lag: Double = 0.2,
                        connected: Bool = true, closed: Bool = false) -> QuoteSignal {
                QuoteHealth.assess(q, at: q.timestamp.addingTimeInterval(age), closed: closed,
                                   connected: connected, arrivalDelay: lag, error: nil).signal
            }
            precondition(signal(next, age: 0.3) == .good)
            precondition(signal(next, age: 1.4, lag: 1.2) == .fair)
            precondition(signal(next, age: 9) == .fair && signal(next, age: 16) == .poor)
            precondition(signal(next, age: 3.4, lag: 3.1) == .poor)
            precondition(signal(backup, age: 0.1) == .fair)
            precondition(signal(next, age: 2, connected: false) == .poor)
            precondition(signal(next, age: 600, closed: true) == .idle)
            var recovery = StreamRecovery()
            precondition(!recovery.needsRestart(previous: next, snapshot: stale, received: later))
            precondition(!recovery.needsRestart(previous: backup, snapshot: backup, received: later))
            precondition(recovery.needsRestart(previous: next, snapshot: backup, received: later))
            precondition(!recovery.needsRestart(previous: next, snapshot: backup, received: later))
            precondition(restored.ingest(PriceQuote(symbol: id, price: next.price, timestamp: later,
                                                   session: next.session, source: .stream), received: later))
            precondition(restored.menuPart(id, label: "TEST") == plain && updates == 2)
            print("PASS stable menu text, signal states and bounded stream recovery")
            restored.setSymbols(["ANT"])
            precondition(restored.quotes.isEmpty && !restored.isSelectedForMenu(id))
            precondition(!restored.ingest(quote, received: now))
            print("PASS watchlist, pins, restart, stale and unsolicited quotes")
            return
        }
        let app = NSApplication.shared
        PreferenceMigration.run()
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
