import AppKit
import SwiftUI
import UserNotifications

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private var item: NSStatusItem!
    private var usage: Usage?
    private var errorMessage: String?
    private var lastUpdated: Date?
    private let loader = UsageLoader()
    private let rules = RuleStore()
    private var ruleError: String?
    private var settingsWindow: NSWindow?
    private let history = HistoryStore()
    private var historyWindow: NSWindow?
    private var update: Updates.Release?
    private var updateTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MenuBar.registerDefaults()
        // A fixed autosave name gives the menu bar item the same identity at each launch.
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "ClaudeUsageBar"
        item.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        UNUserNotificationCenter.current().delegate = self

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.loader.refreshMinutes > 0 else { return }
                // Give Wi-Fi time to reconnect before the app calls the API.
                Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { _ in
                    MainActor.assumeIsolated { self.loader.refresh() }
                }
            }
        }

        // The settings change the menu bar, so the title updates when a setting changes.
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateTitle()
                self?.loader.setAutoRefresh()
            }
        }

        updateTitle()
        loader.onFinish = { [weak self] message, data in self?.finish(message, data) }
        loader.refresh()
        loader.setAutoRefresh()
        startUpdateChecks()
    }

    // Template mode lets macOS tint the icon for light and dark menu bars.
    private static func icon(warning: Bool = false) -> NSImage? {
        let gauge = "gauge.with.dots.needle.67percent"
        let warningSymbol = "exclamationmark.triangle"
        let image = warning
            ? NSImage(systemSymbolName: warningSymbol, accessibilityDescription: String(localized: "Error"))
            : Bundle.main.image(forResource: "claude-icon")
                ?? NSImage(systemSymbolName: gauge, accessibilityDescription: String(localized: "Claude usage"))
        image?.size = NSSize(width: 16, height: 16)
        image?.isTemplate = true
        return image
    }

    // MARK: Title

    private func used(_ limit: Usage.Limit?) -> String {
        guard let percent = limit?.percent else { return String(localized: "N/A") }
        return percent.percentText
    }

    private func updateTitle() {
        let title = NSMutableAttributedString()
        if let usage {
            for (index, value) in MenuBar.values(usage).enumerated() {
                title.append(NSAttributedString(string: index == 0 ? " " : " · "))
                title.append(NSAttributedString(string: value.text, attributes: Self.attributes(value.severity)))
            }
        } else if errorMessage == nil {
            title.append(NSAttributedString(string: " …"))
        }
        let all = NSRange(location: 0, length: title.length)
        title.addAttribute(.font, value: NSFont.menuBarFont(ofSize: 0), range: all)
        item.button?.image = Self.icon(warning: errorMessage != nil)
        item.button?.attributedTitle = title
        // After a failed update, the values are from an earlier update, so they show dimmed.
        item.button?.appearsDisabled = errorMessage != nil && usage != nil
        var toolTip = errorMessage ?? MenuBar.toolTip()
        if errorMessage != nil, let lastUpdated {
            toolTip += "\n" + String(localized: "Values from \(MenuBar.updatedText(lastUpdated))")
        }
        item.button?.toolTip = toolTip
        // VoiceOver reads the name of the app, then the values with their limits, then the error.
        var value = usage.map { MenuBar.accessibilityValue($0) } ?? ""
        if let errorMessage {
            value = [value, String(localized: "Last update failed: \(errorMessage)")]
                .filter { !$0.isEmpty }.joined(separator: ". ")
        }
        item.button?.setAccessibilityLabel(String(localized: "Claude usage"))
        item.button?.setAccessibilityValue(value)
    }

    /// High values show in orange and critical values in red. Other values keep the color of the menu bar.
    private static func attributes(_ severity: MenuBar.Severity) -> [NSAttributedString.Key: Any] {
        switch severity {
        case .normal: [:]
        case .high: [.foregroundColor: NSColor.systemOrange]
        case .critical: [.foregroundColor: NSColor.systemRed]
        }
    }

    // MARK: Fetch

    private func finish(_ message: String?, _ data: Usage?) {
        errorMessage = message
        if let data {
            usage = data
            lastUpdated = Date()
            history.record(data)
            runRules(data)
        }
        updateTitle()
    }

    @objc private func refreshNow() { loader.refresh() }

    @objc private func runClaude() {
        if let error = UsageLoader.runClaude() {
            errorMessage = error
            updateTitle()
        }
    }

    // MARK: About

    // The app has no windows of its own, so it must come to the front for the About window.
    @objc private func showAbout() {
        NSApp.activate()
        // The credits show below the copyright: the license, and links to the website of the developer
        // and to the source code on GitHub.
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let text: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph
        ]
        let credits = NSMutableAttributedString(
            string: String(localized: "Released under the MIT License.") + "\n", attributes: text
        )
        let links = [
            ("marcgoertz.de", "https://marcgoertz.de"),
            ("GitHub", "https://github.com/mrcgrtz/claude-usage-bar")
        ]
        for (index, (title, url)) in links.enumerated() {
            if index > 0 {
                credits.append(NSAttributedString(string: " · ", attributes: text))
            }
            credits.append(NSAttributedString(string: title, attributes: [
                .link: URL(string: url)!, .font: font, .paragraphStyle: paragraph
            ]))
        }
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    // MARK: Menu

    private func resetTime(_ iso: String?) -> String {
        ResetTime.text(Usage.date(iso), timeLeft: UserDefaults.standard.bool(forKey: ResetTime.showsTimeLeftKey))
    }

    /// The menus of macOS 26 show a symbol next to each item. macOS 15 and earlier have no symbols in menus,
    /// and macOS 27 hides most of them again, so the app shows them only on macOS 26.
    private static func menuSymbol(_ name: String) -> NSImage? {
        if #available(macOS 27, *) { return nil }
        guard #available(macOS 26, *) else { return nil }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    @discardableResult
    private func addAction(
        _ menu: NSMenu, _ title: String, _ action: Selector?, key: String = "", symbol: String? = nil
    ) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = self
        entry.image = symbol.flatMap(Self.menuSymbol)
        menu.addItem(entry)
        return entry
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if let usage {
            var rows = usage.limits.map { limit in
                (limit.label, String(localized: "\(used(limit)) used, resets \(resetTime(limit.resets_at))"))
            }
            if let spend = usage.spend, spend.enabled == true, let spent = spend.used, let cap = spend.limit {
                rows.append((String(localized: "Extra usage"), "\(spent.formatted) / \(cap.formatted)"))
            }
            if !rows.isEmpty {
                menu.addInfo(rows: rows)
            }
            menu.addItem(.separator())
            menu.addInfo(rows: [(String(localized: "Updated"), lastUpdated.map { MenuBar.updatedText($0) } ?? "-")])
        }
        if let errorMessage {
            menu.addInfo(errorMessage)
        }
        if loader.isLoginExpired {
            addAction(menu, String(localized: "Run claude in Terminal"), #selector(runClaude), symbol: "terminal")
        }
        if let ruleError {
            menu.addInfo(ruleError)
        }
        menu.addItem(.separator())

        if let update {
            addAction(
                menu, String(localized: "Download Version \(update.version)…"), #selector(openUpdate),
                symbol: "arrow.down.circle"
            )
            menu.addItem(.separator())
        }
        addAction(menu, String(localized: "Refresh Now"), #selector(refreshNow), key: "r", symbol: "arrow.clockwise")

        menu.addItem(.separator())
        addAction(menu, String(localized: "History…"), #selector(showHistory), key: "y", symbol: "chart.xyaxis.line")
        addAction(menu, String(localized: "Settings…"), #selector(showSettings), key: ",", symbol: "gearshape")
        addAction(menu, String(localized: "About ClaudeUsageBar"), #selector(showAbout), symbol: "info.circle")
        // Quit goes to NSApplication, not to this delegate.
        let quit = NSMenuItem(
            title: String(localized: "Quit ClaudeUsageBar"), action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.image = Self.menuSymbol("xmark.rectangle")
        menu.addItem(quit)
    }
}

// MARK: - Rules and settings

extension AppDelegate {
    // MARK: Rules

    private func runRules(_ usage: Usage) {
        for (rule, percent) in rules.check(usage) {
            Task { await runActions(rule, percent: percent, usage: usage) }
        }
        // Reset rules run on time when the app refreshes soon after the reset.
        loader.refresh(at: rules.nextReset(usage)?.addingTimeInterval(30))
    }

    private func runActions(_ rule: Rule, percent: Double, usage: Usage) async {
        var errors: [String] = []
        if rule.notify {
            let name = usage.limits.first { $0.kind == rule.limit.rawValue }?.label ?? rule.limit.name
            let title = rule.trigger == .reset
                ? String(localized: "\(name): limit reset")
                : String(localized: "\(name): \(Double(rule.threshold).percentText) reached")
            if let error = await Notifications.post(title: title, body: summary(rule.limit, usage)) {
                errors.append(error)
            }
        }
        if let shortcut = rule.shortcut {
            let resetsAt = usage.limits.first { $0.kind == rule.limit.rawValue }?.resets_at
            let input = RuleInput(
                event: rule.trigger.rawValue, limit: rule.limit.rawValue, percent: percent,
                threshold: rule.trigger == .threshold ? rule.threshold : nil, resetsAt: resetsAt
            )
            if let error = await Shortcuts.run(shortcut, input: input) {
                errors.append(String(localized: "Shortcut “\(shortcut.name)” failed: \(error)"))
            }
        }
        ruleError = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }

    /// The same text as the row of the limit in the menu.
    private func summary(_ limit: Rule.Limit, _ usage: Usage) -> String {
        if limit == .extra, let spent = usage.spend?.used, let cap = usage.spend?.limit {
            return String(localized: "Extra usage: \(spent.formatted) / \(cap.formatted)")
        }
        let entry = usage.limits.first { $0.kind == limit.rawValue }
        let name = entry?.label ?? limit.name
        return String(localized: "\(name): \(used(entry)) used, resets \(resetTime(entry?.resets_at))")
    }

    // Without this, macOS hides notifications while the app is in front, for example with the Settings window open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    // MARK: Updates

    private func startUpdateChecks() {
        checkForUpdates()
        updateTimer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForUpdates() }
        }
    }

    private func checkForUpdates() {
        guard UserDefaults.standard.bool(forKey: Updates.enabledKey) else {
            update = nil
            return
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        Task { update = await Updates.newerRelease(than: version) }
    }

    @objc private func openUpdate() {
        if let update {
            NSWorkspace.shared.open(update.html_url)
        }
    }

    // MARK: Windows

    @objc private func showHistory() {
        if historyWindow == nil {
            historyWindow = HistoryWindow.make(store: history)
            historyWindow?.center()
        }
        NSApp.activate()
        historyWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindow.make(store: rules)
            settingsWindow?.center()
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
