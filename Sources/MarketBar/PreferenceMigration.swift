import CryptoKit
import Foundation

enum PreferenceMigration {
    // Match only the previous app domain without embedding its personal identifier.
    private static let previousIDHash = "35eba93e14ceb1227e15de12045fed66d89aca17023c056835908bde2cd8828b"
    private static let completed = "MarketBar.migratedPreferencesV1"

    static func run() {
        guard Bundle.main.bundleIdentifier == "io.github.ZAIQuQ.MarketBar",
              !UserDefaults.standard.bool(forKey: completed) else { return }
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences", isDirectory: true)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasPrefix("local.") && name.hasSuffix(".MarketBar.plist") {
            let domain = String(name.dropLast(".plist".count))
            let hash = SHA256.hash(data: Data(domain.utf8)).map { String(format: "%02x", $0) }.joined()
            guard hash == previousIDHash else { continue }
            guard let old = UserDefaults.standard.persistentDomain(forName: domain), !old.isEmpty else { return }
            copy(old, to: .standard)
            return
        }
        UserDefaults.standard.set(true, forKey: completed)
    }

    static func copy(_ old: [String: Any], to defaults: UserDefaults) {
        guard !defaults.bool(forKey: completed) else { return }
        for key in ["MarketBar.watchlist", "MarketBar.menuSymbols"] where defaults.object(forKey: key) == nil {
            if let symbols = old[key] as? [String] { defaults.set(symbols, forKey: key) }
        }
        for key in ["menuSymbolCount", "hideClosedStocks"] where defaults.object(forKey: key) == nil {
            if let value = old[key] as? NSNumber { defaults.set(value, forKey: key) }
        }
        for symbol in defaults.stringArray(forKey: "MarketBar.watchlist") ?? [] {
            let key = "MarketBar.tickDigits." + symbol
            if defaults.object(forKey: key) == nil, let digits = old[key] as? Int, (0...18).contains(digits) {
                defaults.set(digits, forKey: key)
            }
        }
        defaults.set(true, forKey: completed)
    }
}
