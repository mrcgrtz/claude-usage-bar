import Foundation

// Tests of the app logic. ./test.sh compiles this file with the app code and runs it in English with
// US formats, so that the texts and numbers are the same on each Mac.

var failures = 0

@MainActor func expect<Value: Equatable>(_ got: Value, _ want: Value, _ name: String, line: Int = #line) {
    if got == want {
        print("ok    \(name)")
    } else {
        failures += 1
        print("FAIL  \(name) (line \(line)): got \(got), want \(want)")
    }
}

/// A usage response in the format of the API, with the values that a test needs.
func usage(
    session: Double = 0, weekly: Double = 0, fable: Double? = nil, spent: Double = 0,
    sessionReset: String? = "2026-11-11T05:00:00Z"
) -> Usage? {
    let scoped = fable.map {
        #"{"kind":"weekly_scoped","percent":\#($0),"scope":{"model":{"id":null,"display_name":"Fable"}}},"#
    } ?? ""
    let reset = sessionReset.map { "\"\($0)\"" } ?? "null"
    let json = """
        {"limits":[\(scoped)
          {"kind":"session","percent":\(session),"resets_at":\(reset),"scope":null},
          {"kind":"weekly_all","percent":\(weekly),"resets_at":"2026-11-14T22:20:00Z","scope":null}],
         "spend":{"enabled":true,"used":{"amount_minor":\(spent),"exponent":2,"currency":"USD"},
                  "limit":{"amount_minor":5000,"exponent":2,"currency":"USD"}}}
        """
    return try? JSONDecoder().decode(Usage.self, from: Data(json.utf8))
}

/// Settings that the tests can change without changing the settings of the app.
func testDefaults(_ name: String) -> UserDefaults {
    let suite = "ClaudeUsageBarTests.\(name)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

// MARK: - Rules

@MainActor func testRules() {
    let defaults = testDefaults("rules")
    var store = RuleStore(defaults: defaults)
    store.rules = [
        Rule(limit: .weekly, threshold: 80),
        Rule(limit: .session, threshold: 50),
        Rule(limit: .extra, threshold: 90)
    ]
    func due(_ usage: Usage?) -> [String] {
        guard let usage else { return ["invalid usage"] }
        return store.check(usage).map { "\($0.rule.limit.rawValue)@\(Int($0.percent))" }
    }

    expect(due(usage(session: 10, weekly: 70)), [], "no rule runs below its threshold")
    expect(due(usage(session: 55, weekly: 81)), ["weekly_all@81", "session@55"], "rules run at their threshold")
    expect(due(usage(session: 60, weekly: 85)), [], "a rule does not run again while the usage stays above")
    store = RuleStore(defaults: defaults)
    expect(due(usage(session: 60, weekly: 85)), [], "a rule does not run again after a relaunch")
    expect(due(usage(session: 2, weekly: 86)), [], "no rule runs when a limit resets")
    expect(due(usage(session: 51, weekly: 87)), ["session@51"], "a rule runs again after a reset")
    store.rules[0].threshold = 85
    expect(due(usage(session: 51, weekly: 87)), ["weekly_all@87"], "a changed threshold runs again")
    expect(due(usage(session: 51, weekly: 87, spent: 4600)), ["extra@92"], "extra usage is a percentage of the cap")
    store.rules[1].isEnabled = false
    expect(due(usage(session: 1, weekly: 87)), [], "an inactive rule does not run")
    expect(due(usage(session: 70, weekly: 87)), [], "an inactive rule does not run above its threshold")
    store.rules[1].isEnabled = true
    expect(due(usage(session: 70, weekly: 87)), ["session@70"], "an active rule runs again")

    let fable = RuleStore(defaults: testDefaults("fable"))
    fable.rules = [Rule(limit: .weeklyScoped, threshold: 50)]
    expect(fable.check(usage(fable: 50)!).map(\.percent), [50], "a rule can use the weekly limit of one model")

    store.rules.removeAll()
    expect(RuleStore(defaults: defaults).rules, [], "the rules are saved")
}

@MainActor func testResetRules() {
    let store = RuleStore(defaults: testDefaults("resets"))
    store.rules = [Rule(limit: .session, trigger: .reset), Rule(isEnabled: false, limit: .weekly, trigger: .reset)]
    let before = Usage.date("2026-11-11T04:00:00Z")!
    let after = Usage.date("2026-11-11T05:00:30Z")!
    func due(_ usage: Usage?, _ now: Date) -> [String] {
        store.check(usage!, now: now).map { "\($0.rule.limit.rawValue)@\(Int($0.percent))" }
    }
    expect(due(usage(session: 60), before), [], "a reset rule does not run before the first reset")
    expect(due(usage(session: 60), after), [], "a reset rule waits until the API sends the next reset time")
    expect(due(usage(session: 3, sessionReset: "2026-11-11T10:00:00Z"), after), ["session@3"],
           "a reset rule runs when the limit reset")
    expect(due(usage(session: 5, sessionReset: "2026-11-11T10:00:00Z"), after), [], "a reset rule runs once")
    let later = Usage.date("2026-11-11T10:01:00Z")!
    expect(due(usage(session: 0, sessionReset: nil), later), ["session@0"],
           "a reset rule runs when the API sends no new reset time")
    expect(store.nextReset(usage(sessionReset: "2026-11-11T15:00:00Z")!, after: later),
           Usage.date("2026-11-11T15:00:00Z"), "the next reset of an active reset rule")
    expect(store.nextReset(usage(sessionReset: nil)!, after: later), nil,
           "no next reset for an inactive rule or a limit without reset time")

    let old = """
        [{"id":"C9BE8CB6-6335-4FA8-B6DB-BCB77FEF9DDD","isEnabled":true,"limit":"weekly_all",
          "threshold":80,"notify":true}]
        """
    let rules = try? JSONDecoder().decode([Rule].self, from: Data(old.utf8))
    expect(rules?.first?.trigger, .threshold, "a rule of an older version is a threshold rule")
}

@MainActor func testRuleSummary() {
    expect(Rule(limit: .weekly, threshold: 80, notify: true).summary, "Weekly at 80% – Notification", "summary")
    let both = Rule(limit: .session, threshold: 95, notify: true, shortcut: Shortcut(id: "X", name: "Focus"))
    expect(both.summary, "5-hour at 95% – Notification and Shortcut “Focus”", "summary with two actions")
    expect(Rule(limit: .extra, threshold: 50, notify: false).summary, "Extra usage at 50% – No action",
           "summary without actions")
    expect(Rule(limit: .session, trigger: .reset).summary, "5-hour resets – Notification", "summary of a reset rule")
}

// MARK: - Usage

@MainActor func testLabels() {
    let json = """
        {"limits":[
          {"kind":"session","percent":26},
          {"kind":"weekly_all","percent":13},
          {"kind":"weekly_scoped","percent":0,"scope":{"model":{"id":null,"display_name":"Fable"},"surface":null}},
          {"kind":"weekly_scoped","percent":4,"scope":{"model":null,"surface":null}},
          {"kind":"weekly_scoped","percent":5,"scope":"a new format"},
          {"kind":"monthly_thing","percent":1}
        ], "spend":null}
        """
    let limits = (try? JSONDecoder().decode(Usage.self, from: Data(json.utf8)))?.limits ?? []
    expect(limits.map(\.label), [
        "5-hour", "Weekly", "Weekly (Fable)", "Weekly (scoped)", "Weekly (scoped)", "monthly thing"
    ], "labels of the limits, also for a scope in a new format")
}

@MainActor func testMoney() {
    let usage = usage(spent: 1250)
    expect(usage?.spend?.used?.formatted, "$12.50", "an amount in the currency format of the region")
    expect(usage?.percent(.extra), 25, "the extra usage in percent")
}

@MainActor func testResponses() {
    func describe(_ response: UsageResponse) -> String {
        switch response {
        case .usage(let usage): "usage \(usage.limits.count)"
        case .retry(let message, let after): "retry \(after.map { "\(Int($0))" } ?? "-"): \(message)"
        case .loginExpired: "login expired"
        case .failure(let message): "failure: \(message)"
        }
    }
    let body = Data(#"{"limits":[{"kind":"session","percent":1}],"spend":null}"#.utf8)
    expect(describe(.from(status: 200, body: body)), "usage 1", "a good response")
    expect(describe(.from(status: 200, body: Data("<html>".utf8))), "failure: Invalid usage response",
           "a response that is not JSON")
    expect(describe(.from(status: 401, body: Data())), "login expired", "an expired token does not retry")
    expect(describe(.from(status: 429, body: Data(), retryAfter: "120")),
           "retry 120: The usage API is busy (HTTP 429).", "a busy API retries after the Retry-After delay")
    expect(describe(.from(status: 429, body: Data(), retryAfter: "Wed, 21 Oct 2026 07:28:00 GMT")),
           "retry -: The usage API is busy (HTTP 429).", "a Retry-After date uses the normal delay")
    expect(describe(.from(status: 503, body: Data())), "retry -: Usage API returned HTTP 503", "a server error retries")
    expect(describe(.from(status: 404, body: Data())), "failure: Usage API returned HTTP 404",
           "a client error does not retry")
    expect(describe(.from(error: URLError(.notConnectedToInternet))).hasPrefix("retry -: Usage API request failed"),
           true, "a network error retries")
    let delays = (1...6).map { Int(UsageResponse.retryDelay(attempt: $0, limit: 30 * 60) / 60) }
    expect(delays, [1, 2, 4, 8, 16, 30], "the delay doubles up to the auto refresh interval")
}

@MainActor func testCredentials() {
    let json = #"{"claudeAiOauth":{"accessToken":"sk-ant-oat01-x","refreshToken":"r","expiresAt":1794000000000}}"#
    let credentials = Credentials(json: Data(json.utf8))
    expect(credentials?.accessToken, "sk-ant-oat01-x", "the token of Claude Code")
    expect(credentials?.isExpired(now: Date(timeIntervalSince1970: 1_793_999_999)), false, "a valid token")
    expect(credentials?.isExpired(now: Date(timeIntervalSince1970: 1_794_000_000)), true, "an expired token")
    let old = Credentials(json: Data(#"{"claudeAiOauth":{"accessToken":"t"}}"#.utf8))
    expect(old?.isExpired(), false, "a token without an expiry date")
    expect(Credentials(json: Data("not json".utf8)), nil, "an item that is not JSON")
    expect(Credentials(json: Data(#"{"claudeAiOauth":{"accessToken":""}}"#.utf8)), nil, "an empty token")
}

// MARK: - History

@MainActor func testHistory() {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("ClaudeUsageBarTests-history.json")
    try? FileManager.default.removeItem(at: file)
    let store = HistoryStore(file: file)
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let hour: TimeInterval = 60 * 60
    store.record(usage(session: 10, weekly: 5)!, at: start)
    store.record(usage(session: 20, weekly: 6)!, at: start + hour)
    store.record(usage(session: 30, weekly: 7)!, at: start + 5 * hour)
    expect(store.points(.session, since: start).map(\.percent), [10, 20, 30], "the history of a limit")
    expect(store.points(.session, since: start).map(\.segment), [0, 0, 1], "a gap of more than 3 hours")
    expect(store.points(.weekly, since: start + 2 * hour).map(\.percent), [7], "only the points since a date")
    expect(store.points(.weeklyScoped, since: start), [], "no points for a limit without data")
    expect(HistoryStore(file: file).samples.count, 3, "the history is saved")
    testHistoryBuckets()
    store.record(usage(session: 40)!, at: start + 31 * 24 * hour)
    expect(store.samples.count, 1, "samples older than 30 days are removed")
    try? FileManager.default.removeItem(at: file)
}

/// Rising samples every 15 minutes become one point per hour: the highest value, at its own time.
/// The lowest value after a reset keeps a point of its own.
@MainActor func testHistoryBuckets() {
    let store = HistoryStore(file: nil)
    // On the hour, so that the samples fill whole buckets of one hour.
    let start = Date(timeIntervalSinceReferenceDate: 820_000_000 - 820_000_000.truncatingRemainder(dividingBy: 3600))
    let quarter: TimeInterval = 15 * 60
    // The limit resets after 95 %, in the second hour.
    let values: [Double] = [10, 30, 35, 40, 60, 95, 2, 5, 60]
    for (index, value) in values.enumerated() {
        store.record(usage(session: value)!, at: start + Double(index) * quarter)
    }
    let points = store.points(.session, since: start, bucket: 60 * 60)
    expect(points.map(\.percent), [40, 95, 2, 5, 60], "the highest value of each hour, and the low after a reset")
    expect(points.map(\.date), [3, 5, 6, 7, 8].map { start + Double($0) * quarter },
           "each point keeps the time of its sample, for the tooltip")
    expect(store.points(.session, since: start).count, values.count, "without a bucket, each sample is a point")
    store.record(usage(session: 70)!, at: start + 8 * quarter + 4 * 60 * 60)
    expect(store.points(.session, since: start, bucket: 60 * 60).map(\.segment), [0, 0, 0, 0, 0, 1],
           "a gap still starts a new segment")
}

// MARK: - Menu bar

@MainActor func testMenuBar() {
    let defaults = testDefaults("menubar")
    MenuBar.registerDefaults(defaults)
    let data = usage(session: 42, weekly: 18, fable: 7)!
    expect(MenuBar.title(data, defaults: defaults), "42% · 18%", "the 5-hour and weekly limits by default")
    expect(MenuBar.toolTip(defaults: defaults), "Claude usage: 5-hour · Weekly", "tooltip")
    defaults.set(true, forKey: MenuBar.key(.weeklyScoped))
    defaults.set(false, forKey: MenuBar.key(.session))
    expect(MenuBar.title(data, defaults: defaults), "18% · 7%", "the weekly limit of one model")
    defaults.set(true, forKey: MenuBar.showsLeftKey)
    expect(MenuBar.title(data, defaults: defaults), "82% · 93%", "the percentage that is left")
    expect(MenuBar.toolTip(defaults: defaults), "Claude usage left: Weekly · Weekly (single model)",
           "tooltip for the percentage that is left")
    expect(MenuBar.title(usage(weekly: 18)!, defaults: defaults), "82%", "a limit without data is left out")
    for limit in Rule.Limit.allCases {
        defaults.set(false, forKey: MenuBar.key(limit))
    }
    expect(MenuBar.title(data, defaults: defaults), "", "no values when no limit is chosen")
}

@MainActor func testAccessibility() {
    let defaults = testDefaults("accessibility")
    MenuBar.registerDefaults(defaults)
    let data = usage(session: 97, weekly: 84, fable: 7)!
    expect(MenuBar.accessibilityValue(data, defaults: defaults), "5-hour 97% used, critical. Weekly 84% used, high",
           "VoiceOver names each limit and says how high it is")
    defaults.set(true, forKey: MenuBar.showsLeftKey)
    defaults.set(false, forKey: MenuBar.key(.session))
    defaults.set(true, forKey: MenuBar.key(.weeklyScoped))
    expect(MenuBar.accessibilityValue(data, defaults: defaults),
           "Weekly 16% left, high. Weekly (single model) 93% left", "VoiceOver says what is left")
}

@MainActor func testSeverity() {
    expect([0, 79.9, 80, 94.9, 95, 120].map(MenuBar.Severity.init(percentUsed:)),
           [.normal, .normal, .high, .high, .critical, .critical], "orange from 80 %, red from 95 %")
    let defaults = testDefaults("severity")
    MenuBar.registerDefaults(defaults)
    let data = usage(session: 97, weekly: 84)!
    expect(MenuBar.values(data, defaults: defaults).map(\.severity), [.critical, .high], "colors are on by default")
    defaults.set(true, forKey: MenuBar.showsLeftKey)
    expect(MenuBar.values(data, defaults: defaults), [
        MenuBar.Value(text: "3%", severity: .critical), MenuBar.Value(text: "16%", severity: .high)
    ], "the color comes from the percentage used, also when the menu bar shows what is left")
    defaults.set(false, forKey: MenuBar.colorsKey)
    expect(MenuBar.values(data, defaults: defaults).map(\.severity), [.normal, .normal], "colors can be turned off")
}

/// The time format of macOS puts a narrow no-break space before AM and PM.
@MainActor func testResetTime() {
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 11, hour: 21, minute: 30))!
    let soon = now.addingTimeInterval(100 * 60 - 30)
    expect(ResetTime.text(soon, timeLeft: false, now: now), "11:09\u{202F}PM", "the reset time today")
    expect(ResetTime.text(soon, timeLeft: true, now: now), "in 1 hr, 40 min", "the time left, rounded up")
    let later = now.addingTimeInterval((3 * 24 + 2) * 60 * 60)
    expect(ResetTime.text(later, timeLeft: false, now: now), "Sat 11:30\u{202F}PM", "the reset time on another day")
    expect(ResetTime.text(later, timeLeft: true, now: now), "in 3 days, 2 hr", "days and hours left")
    expect(ResetTime.text(now.addingTimeInterval(-60), timeLeft: true, now: now), "in 1 min",
           "a reset time that already passed")
    expect(ResetTime.text(nil, timeLeft: true, now: now), "unknown", "no reset time")
    expect(Usage.date("2026-11-14T22:20:00.123456Z") != nil, true, "a time with fractions of a second")
    expect(Usage.date("2026-11-14T22:20:00Z") != nil, true, "a time without fractions of a second")
}

/// The time format of macOS puts a narrow no-break space before AM and PM.
@MainActor func testUpdatedText() {
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 11, hour: 21, minute: 30))!
    expect(MenuBar.updatedText(now.addingTimeInterval(-20 * 60), now: now), "9:10\u{202F}PM", "a recent update")
    expect(MenuBar.updatedText(now.addingTimeInterval(-2 * 60 * 60), now: now), "7:30\u{202F}PM (2 hours ago)",
           "an older update shows its age")
    expect(MenuBar.updatedText(now.addingTimeInterval(-2 * 24 * 60 * 60), now: now), "Mon 9:30\u{202F}PM (2 days ago)",
           "an update from another day shows the weekday")
}

@MainActor func testUsageGradient() {
    // The gradient of each segment runs from 0 to 100, so its colors change at the same values in each segment.
    let full = UsageGradient.ends(low: 0, high: 100)
    expect([full?.start.y, full?.end.y], [1, 0], "a segment from 0 % to 100 % has the gradient on its own height")
    let top = UsageGradient.ends(low: 60, high: 100)
    expect([top?.start.y, top?.end.y], [2.5, 0], "a segment from 60 % to 100 %: 0 % is far below it")
    let low = UsageGradient.ends(low: 10, high: 50)
    expect([low?.start.y, low?.end.y], [1.25, -1.25], "a segment from 10 % to 50 %: 100 % is far above it")
    expect(UsageGradient.ends(low: 42, high: 42) == nil, true, "a flat segment has no gradient")
    expect(UsageGradient.stops.map(\.location), [0.79, 0.8, 0.94, 0.95],
           "the line is orange at 80 % and red at 95 %, after a blend of 1 point")
}

// MARK: - Updates

@MainActor func testUpdates() {
    expect(Updates.isNewer("0.5", than: "0.4"), true, "0.5 is newer than 0.4")
    expect(Updates.isNewer("0.10", than: "0.9"), true, "0.10 is newer than 0.9")
    expect(Updates.isNewer("1.0", than: "0.9.9"), true, "1.0 is newer than 0.9.9")
    expect(Updates.isNewer("0.4", than: "0.4"), false, "the same version is not newer")
    expect(Updates.isNewer("0.4", than: "0.4.0"), false, "0.4 and 0.4.0 are the same")
    expect(Updates.isNewer("0.3", than: "0.4"), false, "an older version is not newer")
    let release = try? JSONDecoder().decode(Updates.Release.self, from: Data(
        #"{"tag_name":"v0.5","html_url":"https://github.com/mrcgrtz/claude-usage-bar/releases/tag/v0.5"}"#.utf8
    ))
    expect(release?.version, "0.5", "the version of a release tag")
}

// MARK: - Shortcuts

@MainActor func testShortcuts() {
    let output = """
        Turn On Focus (C9BE8CB6-6335-4FA8-B6DB-BCB77FEF9DDD)
        Log (Usage) (0A9C7536-700B-46E2-87BA-5FDEC4C0EF1C)
        Not a shortcut line
        """
    let shortcuts = Shortcuts.parse(output)
    expect(shortcuts.map(\.name), ["Turn On Focus", "Log (Usage)"], "names of shortcuts, also with brackets")
    expect(shortcuts.first?.id, "C9BE8CB6-6335-4FA8-B6DB-BCB77FEF9DDD", "identifier of a shortcut")
}

testRules()
testResetRules()
testRuleSummary()
testLabels()
testMoney()
testResponses()
testCredentials()
testHistory()
testMenuBar()
testSeverity()
testUsageGradient()
testAccessibility()
testUpdatedText()
testResetTime()
testUpdates()
testShortcuts()
print(failures == 0 ? "All tests passed." : "\(failures) tests failed.")
exit(failures == 0 ? 0 : 1)
