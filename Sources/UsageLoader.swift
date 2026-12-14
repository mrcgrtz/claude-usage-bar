import AppKit

// MARK: - Usage loader

/// Gets the usage data: reads the token of Claude Code, calls the usage API, refreshes on a timer
/// and tries again after temporary errors.
@MainActor
final class UsageLoader {
    /// Gets the new data, or an error message, after each try.
    var onFinish: (_ message: String?, _ usage: Usage?) -> Void = { _, _ in }

    private var inFlight = false
    private var timer: Timer?
    /// The interval of the timer, so that the timer changes only when the user chooses another interval.
    private var timerMinutes = 0
    /// After a temporary error, the app tries again sooner than the next auto refresh.
    private var retryTimer: Timer?
    /// A refresh at a fixed time, for example right after a limit resets.
    private var scheduledTimer: Timer?
    private var retryAttempt = 0
    /// While the login is expired, the app checks the Keychain each minute for the new token of Claude Code.
    private var loginTimer: Timer?
    private var expiredToken: String?

    var refreshMinutes: Int {
        UserDefaults.standard.integer(forKey: AutoRefresh.key)
    }

    var isLoginExpired: Bool {
        expiredToken != nil
    }

    func refresh() {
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

    private func finish(_ message: String?, _ data: Usage? = nil) {
        inFlight = false
        if data != nil {
            loginTimer?.invalidate()
            loginTimer = nil
            expiredToken = nil
        }
        onFinish(message, data)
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

    // MARK: Retry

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
    /// Returns an error message when the script cannot be saved.
    static func runClaude() -> String? {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("Renew Claude Login.command")
        do {
            try "#!/bin/sh\nclaude\n".write(to: script, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            NSWorkspace.shared.open(script)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: Auto refresh

    /// Refreshes once at a time, or cancels that refresh when the time is nil. Only when Auto Refresh is on.
    func refresh(at date: Date?) {
        scheduledTimer?.invalidate()
        scheduledTimer = nil
        guard let date, refreshMinutes > 0 else { return }
        let delay = max(date.timeIntervalSinceNow, 1)
        scheduledTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// Starts the timer with the interval from the settings, or stops it when Auto Refresh is off.
    func setAutoRefresh() {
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
}
