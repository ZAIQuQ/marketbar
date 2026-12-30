import Foundation

@main
struct PreferenceChecks {
    static func main() {
        let suite = "MarketBar.Tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let old: [String: Any] = [
            "MarketBar.watchlist": ["MSFT", "AMD"],
            "MarketBar.menuSymbols": [String](),
            "hideClosedStocks": false,
            "menuSymbolCount": 2,
            "MarketBar.tickDigits.MSFT": 3,
            "MarketBar.tickDigits.OTHER": 5,
            "unrelated": true
        ]
        defaults.set(1, forKey: "menuSymbolCount")
        PreferenceMigration.copy(old, to: defaults)
        precondition(defaults.stringArray(forKey: "MarketBar.watchlist") == ["MSFT", "AMD"])
        precondition(defaults.stringArray(forKey: "MarketBar.menuSymbols") == [])
        precondition(defaults.object(forKey: "hideClosedStocks") as? Bool == false)
        precondition(defaults.integer(forKey: "menuSymbolCount") == 1)
        precondition(defaults.integer(forKey: "MarketBar.tickDigits.MSFT") == 3)
        precondition(defaults.object(forKey: "MarketBar.tickDigits.OTHER") == nil)
        precondition(defaults.object(forKey: "unrelated") == nil)
        defaults.removeObject(forKey: "MarketBar.menuSymbols")
        PreferenceMigration.copy(old, to: defaults)
        precondition(defaults.object(forKey: "MarketBar.menuSymbols") == nil)
        print("PASS preference migration, empty pins, exclusions and repeat launches")
    }
}
