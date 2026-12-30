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
