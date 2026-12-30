import AppKit
import SwiftUI
import TickerCore
import Darwin
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let store = MarketStore()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private var screenAwake = true
    private var measure = CommandLine.arguments.contains("--measure-refresh")
    private var samples: [(local: Double, total: Double)] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var terminationSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        statusItem.button?.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        popover.behavior = .transient
        popover.delegate = self
        popover.contentSize = NSSize(width: 360, height: 420)
        popover.contentViewController = NSHostingController(rootView: TickerPanel(store: store))
        store.menuChanged = { [weak self] quote, received in
            self?.updateTitle(trigger: quote, received: received)
        }
        timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateTitle()
                if self?.screenAwake == true { self?.store.recoverMenuIfNeeded(at: Date()) }
            }
        }
        RunLoop.main.add(timer!, forMode: .common)
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.store.stop() }
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.store.reconnect() }
        })
        for (event, awake) in [(NSWorkspace.screensDidSleepNotification, false),
                               (NSWorkspace.screensDidWakeNotification, true)] {
            workspaceObservers.append(center.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.screenAwake = awake
                    self?.updateTitle()
                }
            })
        }
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { NSApplication.shared.terminate(nil) }
            }
        }
        terminationSignal = source
        signal(SIGTERM, SIG_IGN)
        source.resume()
        store.start()
        updateTitle()
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stop()
        timer?.invalidate()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        terminationSignal?.cancel()
        terminationSignal = nil
    }

    @objc private func togglePopover() {
        if popover.isShown { popover.performClose(nil) }
        else { showPopover() }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        popover.contentViewController?.view.window?.makeKey()
    }

    private func updateTitle(trigger: PriceQuote? = nil, received: Date = Date()) {
        guard let button = statusItem.button else { return }
        let now = Date()
        let symbols = store.menuSymbols(at: now)
        let live = screenAwake && !symbols.isEmpty
        if live && activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                            reason: "Update visible menu quotes")
        } else if !live, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
        let parts = zip(symbols, Instrument.menuLabels(symbols)).map { symbol, name in
            let prefix = store.isConnected(symbol: symbol) ? "" : "◌ "
            guard let quote = store.quotes[symbol] else { return "\(prefix)\(name) —" }
            let age = now.timeIntervalSince(quote.timestamp)
            let marker: String
            if age > 60 { marker = "·旧" }
            else if Instrument.isOKX(symbol), age >= 4 { marker = "·\(Int(age))s" }
            else { marker = quote.source == .snapshot ? "≈" : "" }
            return "\(prefix)\(name) \(store.displayPrice(quote))\(marker)"
        }
        let screen = button.window?.screen ?? NSScreen.main
        let width = screen?.auxiliaryTopRightArea?.width ?? (screen?.frame.width ?? 1200) * 0.35
        let title = Instrument.menuTitle(parts) {
            ($0 as NSString).size(withAttributes: [.font: button.font ?? NSFont.menuBarFont(ofSize: 12)]).width <= max(155, width * 0.63)
        }
        if button.title != title {
            button.title = title
            if measure, let trigger, trigger.source == .stream, symbols.first == trigger.symbol,
               button.title == title {
                let written = Date()
                samples.append((written.timeIntervalSince(received), written.timeIntervalSince(trigger.timestamp)))
                if samples.count == 30 {
                    measure = false
                    let local = samples.map { $0.local * 1000 }.sorted()
                    let total = samples.map { $0.total * 1000 }.sorted()
                    let summary = String(format: "30 writes ms local median %.2f p95 %.2f; source median %.1f p95 %.1f max %.1f",
                                         local[14], local[28], total[14], total[28], total[29])
                    Logger(subsystem: "MarketBar", category: "Refresh").notice("\(summary, privacy: .public)")
                    samples.removeAll()
                }
            }
        }
        button.toolTip = "MarketBar · " + store.connectionText + "\n◌ 未连接 · ≈ 快照 · 4s 距上次报价 4 秒 · 旧 超过 60 秒未更新"
    }
}

struct TickerPanel: View {
    @ObservedObject var store: MarketStore
    @AppStorage("hideClosedStocks") private var hideClosed = true
    @State private var editing = false
    @State private var input = ""
    @State private var error: String?

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("MarketBar").font(.headline)
                Spacer()
                if editing {
                    Button("取消") { editing = false }
                    Button("保存", action: save).keyboardShortcut(.defaultAction)
                } else {
                    Button("编辑自选") {
                        input = store.symbols.joined(separator: ", ")
                        error = nil
                        editing = true
                    }
                }
            }
            Divider()
            if editing {
                TextField("输入代码，用逗号或空格分隔", text: $input, axis: .vertical)
                    .lineLimit(3...7).onChange(of: input) { _ in error = nil }
                Text("最多 12 个品种。美股可直接填 AMD、NVDA，其他品种请填数据源的完整代码。")
                    .foregroundStyle(.secondary)
                if let error { Text(error).foregroundStyle(.red) }
                Spacer()
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(store.watchlistSymbols(at: context.date), id: \.self) { symbol in
                                row(symbol, at: context.date)
                                Divider()
                            }
                        }
                    }
                }
                Toggle("休市时在状态栏隐藏美股", isOn: $hideClosed)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text(store.connectionText).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button("重连") { store.reconnect() }
                Button("退出") { NSApp.terminate(nil) }
            }
        }.padding(14).frame(width: 360, height: 420)
    }

    private func row(_ symbol: String, at now: Date) -> some View {
        let pinned = store.isSelectedForMenu(symbol, at: now)
        let closed = store.isStockClosed(symbol, at: now)
        return HStack {
            Button {
                store.setSelectedForMenu(symbol, selected: !pinned)
            } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .foregroundStyle(pinned ? Color.accentColor : Color.secondary)
                    .frame(width: 24, height: 30)
            }.buttonStyle(.plain).help(pinned ? "从状态栏移除" : "固定到状态栏")
            VStack(alignment: .leading, spacing: 3) {
                Text(Instrument.menuLabels([symbol])[0]).font(.headline)
                Text(Instrument.isOKX(symbol) ? Instrument.marketSession(symbol).label : closed ? "美股 · 休市" : "美股")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                if let quote = store.quotes[symbol] {
                    Text(store.displayPrice(quote)).monospacedDigit().fontWeight(.medium)
                    HStack(spacing: 5) {
                        if let change = quote.changePercent {
                            Text(String(format: "%+.2f%%", change))
                                .foregroundStyle(change >= 0 ? Color.green : Color.red)
                                .help(Instrument.isOKX(symbol) ? "过去 24 小时" : "行情源提供的涨跌幅")
                        }
                        if let message = store.symbolErrors[symbol] {
                            Text("更新异常").help(message)
                        } else if now.timeIntervalSince(quote.timestamp) > 60 {
                            Text("旧报价")
                        } else if Instrument.isOKX(symbol), now.timeIntervalSince(quote.timestamp) >= 4 {
                            Text("暂无新报价")
                        } else if quote.source == .snapshot { Text("快照") }
                        Text(quote.timestamp, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute().second()).monospacedDigit()
                    }.font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(store.symbolErrors[symbol] ?? "等待报价").font(.caption)
                }
            }
        }.frame(minHeight: 48)
    }

    private func save() {
        do {
            store.setSymbols(try Watchlist.parse(input))
            editing = false
        } catch { self.error = error.localizedDescription }
    }
}
