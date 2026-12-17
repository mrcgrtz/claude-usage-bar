import Foundation

// MARK: - Menu bar

/// What the menu bar shows. The user chooses it in the General pane of the settings.
enum MenuBar {
    static let showsLeftKey = "menuBarShowsLeft"
    static let colorsKey = "menuBarColors"

    /// How close a limit is to 100 %. The menu bar shows a high value in orange and a critical value in red.
    enum Severity: Equatable {
        case normal, high, critical

        /// The used percentages from which a value is high or critical. The charts in History… use them too.
        static let highPercent: Double = 80
        static let criticalPercent: Double = 95

        init(percentUsed percent: Double) {
            switch percent {
            case Self.criticalPercent...: self = .critical
            case Self.highPercent...: self = .high
            default: self = .normal
            }
        }
    }

    /// A value in the menu bar, for example "42%", with the severity of its limit.
    struct Value: Equatable {
        let text: String
        let severity: Severity
    }

    static func key(_ limit: Rule.Limit) -> String {
        "menuBar.\(limit.rawValue)"
    }

    /// The 5-hour and the weekly limit show by default, as in the versions before this setting.
    /// The other settings get their defaults here too, because the app registers them once at launch.
    static func registerDefaults(_ defaults: UserDefaults = .standard) {
        var values: [String: Any] = [
            showsLeftKey: false, colorsKey: true, ResetTime.showsTimeLeftKey: false,
            Updates.enabledKey: true, AutoRefresh.key: 30
        ]
        for limit in Rule.Limit.allCases {
            values[key(limit)] = limit == .session || limit == .weekly
        }
        defaults.register(defaults: values)
    }

    private static func limits(_ defaults: UserDefaults) -> [Rule.Limit] {
        Rule.Limit.allCases.filter { defaults.bool(forKey: key($0)) }
    }

    /// The values in the menu bar. A limit without data is left out.
    /// The severity always comes from the percentage that the user used, also when the menu bar shows what is left.
    static func values(_ usage: Usage, defaults: UserDefaults = .standard) -> [Value] {
        let showsLeft = defaults.bool(forKey: showsLeftKey)
        let colors = defaults.bool(forKey: colorsKey)
        return limits(defaults)
            .compactMap { usage.percent($0) }
            .map { percent in
                Value(
                    text: (showsLeft ? max(0, 100 - percent) : percent).percentText,
                    severity: colors ? Severity(percentUsed: percent) : .normal
                )
            }
    }

    /// What VoiceOver reads for the menu bar item, for example "5-hour 97% used, critical. Weekly 18% used".
    /// It names each limit, because the menu bar shows only the numbers, and says what the colors say.
    static func accessibilityValue(_ usage: Usage, defaults: UserDefaults = .standard) -> String {
        let showsLeft = defaults.bool(forKey: showsLeftKey)
        let names = limits(defaults).filter { usage.percent($0) != nil }.map(\.name)
        return zip(names, values(usage, defaults: defaults)).map { name, value in
            var text = showsLeft
                ? String(localized: "\(name) \(value.text) left")
                : String(localized: "\(name) \(value.text) used")
            switch value.severity {
            case .normal: break
            case .high: text += ", " + String(localized: "high")
            case .critical: text += ", " + String(localized: "critical")
            }
            return text
        }
        // A full stop between the limits makes VoiceOver pause. A comma is already part of each value.
        .joined(separator: ". ")
    }

    /// The values as text, for example "42% · 18%".
    static func title(_ usage: Usage, defaults: UserDefaults = .standard) -> String {
        values(usage, defaults: defaults).map(\.text).joined(separator: " · ")
    }

    /// The tooltip says which limits the values are, for example "Claude usage: 5-hour · Weekly".
    static func toolTip(defaults: UserDefaults = .standard) -> String {
        let names = limits(defaults).map(\.name).joined(separator: " · ")
        if defaults.bool(forKey: showsLeftKey) {
            return String(localized: "Claude usage left: \(names)")
        }
        return String(localized: "Claude usage: \(names)")
    }

    /// The time of the last update, for example "8:17 PM". Older data also shows its age,
    /// for example "Wed 8:17 PM (2 days ago)", so that old values are easy to see.
    static func updatedText(_ date: Date, now: Date = Date()) -> String {
        let time = Calendar.current.isDate(date, inSameDayAs: now)
            ? date.formatted(.dateTime.hour().minute())
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        guard now.timeIntervalSince(date) >= 60 * 60 else { return time }
        let age = RelativeDateTimeFormatter().localizedString(for: date, relativeTo: now)
        return "\(time) (\(age))"
    }
}
