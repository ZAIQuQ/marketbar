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
            precondition(restored.ingest(quote, received: now))
            let stale = PriceQuote(symbol: id, price: 5, timestamp: now, session: .perpetual, source: .snapshot)
            precondition(!restored.ingest(stale, received: now))
            restored.setSymbols(["ANT"])
            precondition(restored.quotes.isEmpty && !restored.isSelectedForMenu(id))
            precondition(!restored.ingest(quote, received: now))
            print("PASS watchlist, pins, restart, stale and unsolicited quotes")
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
