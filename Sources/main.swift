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
    private var inFlight = false
    private var timer: Timer?
    /// After a temporary error, the app tries again sooner than the next auto refresh.
    private var retryTimer: Timer?
    private var retryAttempt = 0
    /// While the login is expired, the app checks the Keychain each minute for the new token of Claude Code.
    private var loginTimer: Timer?
    private var expiredToken: String?
    /// The interval of the timer, so that the timer changes only when the user chooses another interval.
    private var timerMinutes = 0
    private let rules = RuleStore()
    private var ruleError: String?
    private var settingsWindow: NSWindow?
    private var update: Updates.Release?
    private var updateTimer: Timer?

    private var refreshMinutes: Int {
        UserDefaults.standard.integer(forKey: AutoRefresh.key)
    }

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
                guard let self, self.refreshMinutes > 0 else { return }
                // Give Wi-Fi time to reconnect before the app calls the API.
                Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { _ in
                    MainActor.assumeIsolated { self.refresh() }
                }
            }
        }

        // The settings change the menu bar, so the title updates when a setting changes.
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateTitle()
                self?.setAutoRefresh()
            }
        }

        updateTitle()
        refresh()
        setAutoRefresh()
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
        let title: String
        if let usage {
            let values = MenuBar.title(usage)
            title = values.isEmpty ? "" : " " + values
        } else {
            title = errorMessage != nil ? "" : " …"
        }
        item.button?.image = Self.icon(warning: errorMessage != nil)
        item.button?.title = title
        // After a failed update, the values are from an earlier update, so they show dimmed.
        item.button?.appearsDisabled = errorMessage != nil && usage != nil
        var toolTip = errorMessage ?? MenuBar.toolTip()
        if errorMessage != nil, let lastUpdated {
            toolTip += "\n" + String(localized: "Values from \(MenuBar.updatedText(lastUpdated))")
        }
        item.button?.toolTip = toolTip
    }

    // MARK: Fetch

    private func finish(_ message: String?, _ data: Usage? = nil) {
        inFlight = false
        errorMessage = message
        if let data {
            loginTimer?.invalidate()
            loginTimer = nil
            expiredToken = nil
            usage = data
            lastUpdated = Date()
            runRules(data)
        }
        updateTitle()
    }

    private func refresh() {
        guard !inFlight else { return }
        inFlight = true
        retryTimer?.invalidate()
        retryTimer = nil
        Task {
            guard let credentials = await Self.readCredentials() else {
                return finish(String(localized: "Claude Code Keychain credentials unavailable"))
            }
            // An expired token gets HTTP 401, so the app does not send it.
            if credentials.isExpired() {
                return loginExpired(credentials.accessToken)
            }
            await fetch(credentials.accessToken)
        }
    }

    // The security CLI reads the item that Claude Code wrote, as the Hammerspoon version did.
    private nonisolated static func readCredentials() async -> Credentials? {
        await withCheckedContinuation { continuation in
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
            process.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { _ in
                continuation.resume(returning: Credentials(json: pipe.fileHandleForReading.readDataToEndOfFile()))
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }

    // MARK: Expired login

    /// Shows the error and waits for Claude Code to save a new token. The Keychain check does not use the network.
    private func loginExpired(_ token: String) {
        expiredToken = token
        retryAttempt = 0
        finish(Credentials.expiredMessage)
        guard loginTimer == nil else { return }
        loginTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForNewLogin() }
        }
    }

    private func checkForNewLogin() {
        Task {
            guard let credentials = await Self.readCredentials(),
                  credentials.accessToken != expiredToken, !credentials.isExpired()
            else { return }
            loginTimer?.invalidate()
            loginTimer = nil
            expiredToken = nil
            refresh()
        }
    }

    /// Opens Terminal with a script that runs claude. Claude Code then renews its token.
    @objc private func runClaude() {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("Renew Claude Login.command")
        do {
            try "#!/bin/sh\nclaude\n".write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            NSWorkspace.shared.open(script)
        } catch {
            errorMessage = error.localizedDescription
            updateTitle()
        }
    }

    private func fetch(_ token: String) async {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        let response: UsageResponse
        do {
            let (body, urlResponse) = try await URLSession.shared.data(for: request)
            let http = urlResponse as? HTTPURLResponse
            response = .from(
                status: http?.statusCode ?? 0, body: body, retryAfter: http?.value(forHTTPHeaderField: "Retry-After")
            )
        } catch {
            response = .from(error: error)
        }
        switch response {
        case .usage(let data):
            retryAttempt = 0
            finish(nil, data)
        case .loginExpired:
            loginExpired(token)
        case .failure(let message):
            retryAttempt = 0
            finish(message)
        case .retry(let message, let after):
            finish(scheduleRetry(message, after: after))
        }
    }

    /// Tries again after a temporary error, but only when Auto Refresh is on.
    /// Returns the error message with the time of the next try.
    private func scheduleRetry(_ message: String, after: TimeInterval?) -> String {
        guard refreshMinutes > 0 else { return message }
        retryAttempt += 1
        let limit = TimeInterval(refreshMinutes * 60)
        let delay = min(after ?? UsageResponse.retryDelay(attempt: retryAttempt, limit: limit), limit)
        retryTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        let time = Date().addingTimeInterval(delay).formatted(.dateTime.hour().minute())
        return message + "\n" + String(localized: "Next try at \(time).")
    }

    // MARK: Auto refresh

    /// Starts the timer with the interval from the settings, or stops it when Auto Refresh is off.
    private func setAutoRefresh() {
        let minutes = refreshMinutes
        guard minutes != timerMinutes else { return }
        timerMinutes = minutes
        timer?.invalidate()
        timer = nil
        if minutes > 0 {
            timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    @objc private func refreshNow() { refresh() }

    // MARK: About

    // The app has no windows of its own, so it must come to the front for the About window.
    @objc private func showAbout() {
        NSApp.activate()
        // The credits show below the copyright: the license and a link to the website of the developer.
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let credits = NSMutableAttributedString(
            string: String(localized: "Released under the MIT License.") + "\n",
            attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph]
        )
        credits.append(NSAttributedString(string: "marcgoertz.de", attributes: [
            .link: URL(string: "https://marcgoertz.de")!,
            .font: font,
            .paragraphStyle: paragraph
        ]))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    // MARK: Menu

    private static let isoParsers: [ISO8601DateFormatter] = {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return [fractional, ISO8601DateFormatter()]
    }()

    private func resetTime(_ iso: String?) -> String {
        guard let iso, let date = Self.isoParsers.lazy.compactMap({ $0.date(from: iso) }).first else {
            return String(localized: "unknown")
        }
        // The format style follows the 12- or 24-hour setting and the language of the Mac.
        if Calendar.current.isDateInToday(date) {
            return date.formatted(.dateTime.hour().minute())
        }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    @discardableResult
    private func addAction(_ menu: NSMenu, _ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = self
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
        if expiredToken != nil {
            addAction(menu, String(localized: "Run claude in Terminal"), #selector(runClaude))
        }
        if let ruleError {
            menu.addInfo(ruleError)
        }
        menu.addItem(.separator())

        if let update {
            addAction(menu, String(localized: "Download Version \(update.version)…"), #selector(openUpdate))
            menu.addItem(.separator())
        }
        addAction(menu, String(localized: "Refresh Now"), #selector(refreshNow), key: "r")

        menu.addItem(.separator())
        addAction(menu, String(localized: "Settings…"), #selector(showSettings), key: ",")
        addAction(menu, String(localized: "About ClaudeUsageBar"), #selector(showAbout))
        // Quit goes to NSApplication, not to this delegate.
        let quit = #selector(NSApplication.terminate(_:))
        menu.addItem(NSMenuItem(title: String(localized: "Quit ClaudeUsageBar"), action: quit, keyEquivalent: "q"))
    }
}

// MARK: - Rules and settings

extension AppDelegate {
    // MARK: Rules

    private func runRules(_ usage: Usage) {
        for (rule, percent) in rules.check(usage) {
            Task { await runActions(rule, percent: percent, usage: usage) }
        }
    }

    private func runActions(_ rule: Rule, percent: Double, usage: Usage) async {
        var errors: [String] = []
        if rule.notify {
            let name = usage.limits.first { $0.kind == rule.limit.rawValue }?.label ?? rule.limit.name
            let title = String(localized: "\(name): \(Double(rule.threshold).percentText) reached")
            if let error = await Notifications.post(title: title, body: summary(rule.limit, usage)) {
                errors.append(error)
            }
        }
        if let shortcut = rule.shortcut {
            let resetsAt = usage.limits.first { $0.kind == rule.limit.rawValue }?.resets_at
            let input = RuleInput(
                limit: rule.limit.rawValue, percent: percent, threshold: rule.threshold, resetsAt: resetsAt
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

    // MARK: Settings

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
