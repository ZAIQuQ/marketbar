import Combine
import Foundation
import TickerCore

/// Owns one stream and bounded snapshot refreshes. Quote timestamps, rather than
/// request completion order, decide which price is allowed onto the screen.
@MainActor
final class MarketStore: ObservableObject {
    @Published private(set) var symbols: [String]
    /// Nil preserves the previous automatic selection until the first edit.
    /// An empty array means the user intentionally wants the compact app name.
    @Published private(set) var selectedMenuSymbols: [String]?
    @Published private(set) var quotes: [String: PriceQuote] = [:]
    @Published private(set) var connectionText = "尚未连接"
    @Published private(set) var connected = false
    // The status item must not wait for the next clock tick.
    var menuChanged: ((PriceQuote?, Date) -> Void)?
    private var recovery = StreamRecovery()
    private var arrivalDelay: [String: TimeInterval] = [:]
    private var nextRecovery = Date.distantPast
    private var recoveryTask: Task<Void, Never>?
    @Published private(set) var symbolErrors: [String: String] = [:]

    private let defaults: UserDefaults
    private let session: URLSession
    private var running = false
    private var generation: UInt64 = 0
    private var socket: URLSessionWebSocketTask?
    private var streamTask: Task<Void, Never>?
    private var keepaliveTask: Task<Void, Never>?
    private var pollingTask: Task<Void, Never>?
    private var snapshotTask: Task<Void, Never>?
    private var okxClient: OKXClient?
    private var tradingSchedules: [String: EquityTradingSchedule] = [:]
    private var yahooConnected = false
    private var yahooStatus = "尚未连接"
    private var okxConnected = false
    private var okxStatus = "尚未连接"
    private var okxStreamErrors: [String: String] = [:]

    func isConnected(symbol: String) -> Bool {
        Instrument.isOKX(symbol) ? okxConnected : yahooConnected
    }

    func menuPart(_ symbol: String, label: String) -> String {
        guard let quote = quotes[symbol] else { return "\(label) —" }
        return "\(label) \(displayPrice(quote))"
    }

    func health(_ symbol: String, at now: Date) -> QuoteHealth {
        QuoteHealth.assess(quotes[symbol], at: now, closed: isStockClosed(symbol, at: now),
                           connected: isConnected(symbol: symbol), arrivalDelay: arrivalDelay[symbol],
                           error: symbolErrors[symbol])
    }

    func connectionLabel(symbol: String) -> String {
        Instrument.isOKX(symbol) ? okxStatus : yahooStatus
    }

    func isStockClosed(_ symbol: String, at now: Date) -> Bool {
        EquityMarketClock.isClosed(symbol: symbol, at: now, schedule: tradingSchedules[symbol])
    }

    func menuSymbols(at now: Date) -> [String] {
        let hideClosed = defaults.object(forKey: "hideClosedStocks") == nil || defaults.bool(forKey: "hideClosedStocks")
        let candidates = selectedMenuSymbols ?? symbols
        let visible = candidates.filter { symbols.contains($0) && (!hideClosed || !isStockClosed($0, at: now)) }
        if selectedMenuSymbols != nil { return visible }
        let configured = defaults.integer(forKey: "menuSymbolCount")
        return Array(visible.prefix(configured == 0 ? 2 : min(3, max(1, configured))))
    }

    func isSelectedForMenu(_ symbol: String, at now: Date = Date()) -> Bool {
        (selectedMenuSymbols ?? menuSymbols(at: now)).contains(symbol)
    }

    func setSelectedForMenu(_ symbol: String, selected: Bool, at now: Date = Date()) {
        guard symbols.contains(symbol) else { return }
        if let saved = selectedMenuSymbols, saved.contains(symbol) == selected { return }
        var selection = selectedMenuSymbols ?? menuSymbols(at: now)
        selection.removeAll { $0 == symbol }
        if selected { selection.append(symbol) }
        guard selection != selectedMenuSymbols else { return }
        selectedMenuSymbols = selection
        defaults.set(selection, forKey: "MarketBar.menuSymbols")
        menuChanged?(nil, now)
    }

    func watchlistSymbols(at now: Date) -> [String] {
        var trading: [String] = []
        var closed: [String] = []
        for symbol in symbols {
            if isStockClosed(symbol, at: now) { closed.append(symbol) }
            else { trading.append(symbol) }
        }
        return trading + closed
    }

    private func updateConnectionSummary() {
        let usesYahoo = symbols.contains { !Instrument.isOKX($0) }
        let usesOKX = symbols.contains { Instrument.isOKX($0) }
        connected = (!usesYahoo || yahooConnected) && (!usesOKX || okxConnected)
        if usesYahoo && usesOKX {
            connectionText = connected ? "行情已连接" : "Yahoo：\(yahooStatus) · OKX：\(okxStatus)"
        } else { connectionText = usesOKX ? okxStatus : yahooStatus }
    }

    private func updateYahooStatus(_ value: Bool, _ text: String) {
        yahooConnected = value
        yahooStatus = text
        updateConnectionSummary()
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.stringArray(forKey: "MarketBar.watchlist") ?? ["AMD", "NVDA"]
        let normalized = (try? Watchlist.parse(stored.joined(separator: ","))) ?? ["AMD", "NVDA"]
        symbols = normalized
        if let saved = defaults.stringArray(forKey: "MarketBar.menuSymbols") {
            var seen = Set<String>()
            selectedMenuSymbols = saved.filter { normalized.contains($0) && seen.insert($0).inserted }
        } else { selectedMenuSymbols = nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 15
        session = URLSession(configuration: configuration)
    }

    private var precisionTasks: [Task<Void, Never>] = []
    @Published private var tickDigits: [String: Int] = [:]

    func priceDigits(_ symbol: String) -> Int {
        guard Instrument.isOKX(symbol) else { return 2 }
        return tickDigits[symbol] ?? defaults.object(forKey: "MarketBar.tickDigits." + symbol) as? Int
            ?? (symbol == "BTW-USDT-SWAP" ? 4 : 2)
    }

    func displayPrice(_ quote: PriceQuote) -> String {
        Instrument.priceText(quote.price, digits: priceDigits(quote.symbol))
    }

    private func refreshPrecision(_ symbol: String, token: UInt64) async {
        let type = Instrument.isOKXSpot(symbol) ? "SPOT" : "SWAP"
        guard let url = URL(string: "https://www.okx.com/api/v5/public/instruments?instType=\(type)&instId=\(symbol)") else { return }
        struct Metadata: Decodable {
            struct Item: Decodable { let instId: String, tickSz: String }
            let data: [Item]
        }
        while isCurrent(token), !Task.isCancelled {
            var delay: UInt64 = 60
            if let (data, _) = try? await session.data(from: url),
               let result = try? JSONDecoder().decode(Metadata.self, from: data),
               let item = result.data.first(where: { $0.instId == symbol }),
               let digits = Instrument.tickDigits(item.tickSz) {
                guard isCurrent(token), !Task.isCancelled else { return }
                if tickDigits[symbol] != digits {
                    tickDigits[symbol] = digits
                    menuChanged?(nil, Date())
                    defaults.set(digits, forKey: "MarketBar.tickDigits." + symbol)
                }
                delay = 3600
            }
            do { try await Task.sleep(nanoseconds: delay * 1_000_000_000) }
            catch { return }
        }
    }

    func start() {
        guard !running else { return }
        running = true
        nextRecovery = Date().addingTimeInterval(4)
        generation &+= 1
        let token = generation
        if defaults === UserDefaults.standard {
            precisionTasks = symbols.filter(Instrument.isOKX).map { symbol in
                Task { [weak self] in
                    await self?.refreshPrecision(symbol, token: token)
                }
            }
        }
        if symbols.contains(where: { !Instrument.isOKX($0) }) {
            streamTask = Task { [weak self] in await self?.runStream(generation: token) }
        }
        let okxSymbols = symbols.filter { Instrument.isOKX($0) }
        if !okxSymbols.isEmpty {
            let client = OKXClient(onTicker: { [weak self] ticker in
                guard let self, self.isCurrent(token) else { return }
                let now = Date()
                self.ingest(ticker.quote, received: now)
            }, onStatus: { [weak self] connected, message in
                guard let self, self.isCurrent(token) else { return }
                self.okxConnected = connected
                self.okxStatus = message
                self.updateConnectionSummary()
            }, onError: { [weak self] symbol, message in
                guard let self, self.isCurrent(token) else { return }
                self.okxStreamErrors[symbol] = message.isEmpty ? nil : message
                self.symbolErrors[symbol] = self.okxStreamErrors[symbol]
            })
            okxClient = client
            client.start(symbols: okxSymbols)
        }
        refreshSnapshots()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 60_000_000_000) }
                catch { return }
                guard let self, self.isCurrent(token) else { return }
                self.refreshSnapshots()
            }
        }
    }

    func stop() {
        precisionTasks.forEach { $0.cancel() }
        precisionTasks.removeAll()
        running = false
        generation &+= 1
        streamTask?.cancel()
        keepaliveTask?.cancel()
        pollingTask?.cancel()
        recoveryTask?.cancel()
        recoveryTask = nil
        nextRecovery = .distantPast
        snapshotTask?.cancel()
        okxClient?.stop()
        okxClient = nil
        okxStreamErrors.removeAll()
        recovery = StreamRecovery()
        socket?.cancel(with: .goingAway, reason: nil)
        streamTask = nil
        keepaliveTask = nil
        pollingTask = nil
        snapshotTask = nil
        socket = nil
        connected = false
        yahooConnected = false
        okxConnected = false
        yahooStatus = "已暂停"
        okxStatus = "已暂停"
        connectionText = "已暂停"
    }

    func reconnect() {
        stop()
        start()
    }

    func setSymbols(_ values: [String]) {
        guard let normalized = try? Watchlist.parse(values.joined(separator: ",")),
              normalized != symbols else { return }
        let wasRunning = running
        stop()
        symbols = normalized
        defaults.set(normalized, forKey: "MarketBar.watchlist")
        if let selection = selectedMenuSymbols {
            let retained = selection.filter { normalized.contains($0) }
            selectedMenuSymbols = retained
            defaults.set(retained, forKey: "MarketBar.menuSymbols")
        }
        let selected = Set(normalized)
        arrivalDelay = arrivalDelay.filter { selected.contains($0.key) }
        quotes = quotes.filter { selected.contains($0.key) }
        symbolErrors = symbolErrors.filter { selected.contains($0.key) }
        if wasRunning { start() }
        menuChanged?(nil, Date())
    }

    func refreshSnapshots() {
        guard running, snapshotTask == nil else { return }
        let token = generation
        let requestedSymbols = symbols
        let client = session
        snapshotTask = Task { [weak self] in
            await withTaskGroup(of: SnapshotResult.self) { group in
                for symbol in requestedSymbols {
                    group.addTask { await Self.fetchSnapshot(symbol: symbol, session: client) }
                }
                for await result in group {
                    guard let self, self.isCurrent(token), !Task.isCancelled else {
                        group.cancelAll()
                        return
                    }
                    if let quote = result.quote {
                        self.ingest(quote, received: Date())
                        self.symbolErrors[result.symbol] = self.okxStreamErrors[result.symbol]
                    } else if let error = result.error {
                        // A failed fallback request is separate from transport health.
                        self.symbolErrors[result.symbol] = error
                    }
                    if let schedule = result.schedule { self.tradingSchedules[result.symbol] = schedule }
                }
            }
            guard let self, self.isCurrent(token) else { return }
            self.snapshotTask = nil
        }
    }

    /// False for stale, future-dated or unsolicited quotes. Snapshot responses
    /// must never rewind a more recent streamed price.
    @discardableResult
    func ingest(_ quote: PriceQuote, received: Date) -> Bool {
        guard symbols.contains(quote.symbol), quote.price.isFinite, quote.price > 0,
              quote.timestamp.timeIntervalSince1970.isFinite,
              quote.timestamp <= received.addingTimeInterval(30) else { return false }
        let old = quotes[quote.symbol]
        if let previous = old {
            guard quote.timestamp >= previous.timestamp else { return false }
            if quote.timestamp == previous.timestamp,
               previous.source == .stream, quote.source == .snapshot { return false }
        }
        let receivedDelay = received.timeIntervalSince(quote.timestamp)
        arrivalDelay[quote.symbol] = quote.source == .stream ? receivedDelay : nil
        quotes[quote.symbol] = quote
        if quote.source == .stream, symbolErrors[quote.symbol] != okxStreamErrors[quote.symbol] {
            symbolErrors[quote.symbol] = okxStreamErrors[quote.symbol]
        }
        if old?.price != quote.price {
            if (selectedMenuSymbols ?? symbols).contains(quote.symbol) {
                menuChanged?(quote, received)
            }
        }
        return true
    }

    // A healthy sibling subscription can hide a stalled ticker on a shared socket.
    // Check only visible, stale tickers. Quiet stocks can legitimately go minutes without trades.
    func recoveryCandidates(at now: Date) -> [String] {
        menuSymbols(at: now).filter { symbol in
            guard Instrument.isOKX(symbol) else { return false }
            return now.timeIntervalSince(quotes[symbol]?.timestamp ?? .distantPast) >= 4
        }
    }

    func recoverMenuIfNeeded(at now: Date) {
        guard running, recoveryTask == nil, now >= nextRecovery else { return }
        let stale = recoveryCandidates(at: now)
        guard !stale.isEmpty else { return }
        nextRecovery = now.addingTimeInterval(4)
        let token = generation
        let client = session
        let expectedSocket = okxClient?.connectionID
        recoveryTask = Task { [weak self] in
            await withTaskGroup(of: SnapshotResult.self) { group in
                for symbol in stale {
                    group.addTask { await Self.fetchOKXSnapshot(symbol: symbol, session: client) }
                }
                for await result in group {
                    guard let self, self.isCurrent(token), !Task.isCancelled else {
                        group.cancelAll()
                        return
                    }
                    let received = Date()
                    if self.menuSymbols(at: received).contains(result.symbol), let quote = result.quote {
                        let previous = self.quotes[result.symbol]
                        if self.ingest(quote, received: received), self.okxConnected,
                           let expectedSocket, self.okxClient?.connectionID == expectedSocket,
                           self.okxStreamErrors[result.symbol] == nil,
                           self.recovery.needsRestart(previous: previous, snapshot: quote, received: received) {
                            self.okxClient?.restartStalledStream()
                        }
                    }
                }
            }
            guard let self, self.isCurrent(token) else { return }
            self.recoveryTask = nil
        }
    }

    private func isCurrent(_ token: UInt64) -> Bool {
        running && generation == token
    }

    private func runStream(generation token: UInt64) async {
        var failures = 0
        while isCurrent(token), !Task.isCancelled {
            updateYahooStatus(false, failures == 0 ? "正在连接推送…" : "正在重新连接…")
            var request = URLRequest(url: URL(string: "wss://streamer.finance.yahoo.com/?version=2")!)
            request.setValue("Mozilla/5.0 MarketBar/1.0", forHTTPHeaderField: "User-Agent")
            let currentSocket = session.webSocketTask(with: request)
            socket = currentSocket
            currentSocket.resume()
            let began = Date()
            do {
                try await subscribe(on: currentSocket)
                guard isCurrent(token), !Task.isCancelled else {
                    currentSocket.cancel(with: .goingAway, reason: nil)
                    return
                }
                updateYahooStatus(true, "推送已连接 · 等待报价")
                startKeepalive(on: currentSocket, generation: token)
                while isCurrent(token), !Task.isCancelled {
                    let message = try await currentSocket.receive()
                    let text: String?
                    switch message {
                    case .string(let value): text = value
                    case .data(let data): text = String(data: data, encoding: .utf8)
                    @unknown default: text = nil
                    }
                    guard isCurrent(token), !Task.isCancelled else { return }
                    if let text {
                        do {
                            if let quote = try YahooDecoder.stream(text) {
                                let accepted = ingest(quote, received: Date())
                                if accepted, yahooStatus != "推送已连接" { updateYahooStatus(true, "推送已连接") }
                            }
                        } catch {
                            updateYahooStatus(true, "推送格式异常 · 使用备用快照")
                        }
                    }
                }
            } catch {
                guard isCurrent(token), !Task.isCancelled else { return }
            }
            guard isCurrent(token), !Task.isCancelled else { return }
            keepaliveTask?.cancel()
            keepaliveTask = nil
            currentSocket.cancel(with: .goingAway, reason: nil)
            if socket === currentSocket { socket = nil }
            if Date().timeIntervalSince(began) >= 30 { failures = 0 }
            failures = min(failures + 1, 6)
            let delay = min(pow(2, Double(failures)), 60) + Double.random(in: 0...1)
            updateYahooStatus(false, "推送断开 · \(Int(delay)) 秒后重连")
            do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            catch { return }
        }
    }

    private func subscribe(on socket: URLSessionWebSocketTask) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["subscribe": symbols.filter { !Instrument.isOKX($0) }])
        try await socket.send(.string(String(decoding: body, as: UTF8.self)))
    }

    private func startKeepalive(on currentSocket: URLSessionWebSocketTask, generation token: UInt64) {
        keepaliveTask?.cancel()
        keepaliveTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 15_000_000_000) }
                catch { return }
                guard let self, self.isCurrent(token), self.socket === currentSocket else { return }
                do {
                    try await self.subscribe(on: currentSocket)
                    try await Self.ping(currentSocket)
                } catch {
                    guard self.isCurrent(token), self.socket === currentSocket else { return }
                    // Cancelling wakes the receive loop, the sole owner of retries.
                    currentSocket.cancel(with: .goingAway, reason: nil)
                    return
                }
            }
        }
    }

    private nonisolated static func ping(_ socket: URLSessionWebSocketTask) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let completion = PingCompletion(continuation)
            socket.sendPing { error in
                completion.finish(error)
            }
            // A half-open connection must not remain labelled connected forever.
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
                completion.finish(URLError(.timedOut))
            }
        }
    }

    private final class PingCompletion: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, Error>?

        init(_ continuation: CheckedContinuation<Void, Error>) {
            self.continuation = continuation
        }

        func finish(_ error: Error?) {
            lock.lock()
            let pending = continuation
            continuation = nil
            lock.unlock()
            guard let pending else { return }
            if let error { pending.resume(throwing: error) }
            else { pending.resume() }
        }
    }

    private struct SnapshotResult: @unchecked Sendable {
        let symbol: String
        let quote: PriceQuote?
        let schedule: EquityTradingSchedule?
        let error: String?
    }

    private nonisolated static func fetchSnapshot(symbol: String, session: URLSession) async -> SnapshotResult {
        if Instrument.isOKX(symbol) { return await fetchOKXSnapshot(symbol: symbol, session: session) }
        var lastError = "备用快照暂不可用"
        for host in ["query2.finance.yahoo.com", "query1.finance.yahoo.com"] {
            guard !Task.isCancelled else { break }
            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            components.path = "/v8/finance/chart/\(symbol)"
            components.queryItems = [
                URLQueryItem(name: "interval", value: "1m"),
                URLQueryItem(name: "range", value: "1d"),
                URLQueryItem(name: "includePrePost", value: "true")
            ]
            guard let url = components.url else { continue }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            do {
                let (data, response) = try await session.data(for: request)
                guard let response = response as? HTTPURLResponse else { continue }
                guard response.statusCode == 200 else {
                    switch response.statusCode {
                    case 404: lastError = "未找到此股票的快照"
                    case 429: lastError = "备用快照被限流 · 稍后重试"
                    default: lastError = "备用快照请求失败（\(response.statusCode)）"
                    }
                    continue
                }
                do {
                    let result = try YahooDecoder.chart(data, expectedSymbol: symbol)
                    let schedule = EquityMarketClock.schedule(from: data, fetchedAt: Date())
                    return SnapshotResult(symbol: symbol, quote: result.quote, schedule: schedule, error: nil)
                } catch {
                    lastError = "备用快照无有效报价或格式异常"
                }
            } catch {
                if Task.isCancelled { break }
                lastError = "备用快照网络连接失败"
            }
        }
        return SnapshotResult(symbol: symbol, quote: nil, schedule: nil, error: lastError)
    }

    private nonisolated static func fetchOKXSnapshot(symbol: String, session: URLSession) async -> SnapshotResult {
        let tickerResult = await okxData(path: "/api/v5/market/ticker", symbol: symbol, session: session)
        var ticker: OKXTicker?
        var failure: String?
        do { ticker = try OKXDecoder.ticker(tickerResult.get(), expectedSymbol: symbol, source: .snapshot) }
        catch { failure = "OKX 报价暂不可用：\(error.localizedDescription)" }
        return SnapshotResult(symbol: symbol, quote: ticker?.quote, schedule: nil, error: failure)
    }

    private nonisolated static func okxData(path: String, symbol: String,
                                           session: URLSession) async -> Result<Data, Error> {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.okx.com"
        components.path = path
        components.queryItems = [URLQueryItem(name: "instId", value: symbol)]
        guard let url = components.url else { return .failure(URLError(.badURL)) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 4_194_304 else {
                return .failure(URLError(.badServerResponse))
            }
            return .success(data)
        } catch { return .failure(error) }
    }
}
