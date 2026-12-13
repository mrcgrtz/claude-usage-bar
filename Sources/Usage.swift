import Foundation

// MARK: - Usage API model

struct Usage: Decodable {
    let limits: [Limit]
    let spend: Spend?

    struct Limit: Decodable {
        let kind: String
        let percent: Double?
        let resets_at: String?
        /// What a scoped limit counts, for example the usage of one model.
        let scope: Scope?

        /// The name of the limit in the menu, for example "Weekly (Fable)" for the weekly limit of one model.
        var label: String {
            switch kind {
            case "session":
                return String(localized: "5-hour")
            case "weekly_all":
                return String(localized: "Weekly")
            case "weekly_scoped":
                guard let name = scope?.name else { return String(localized: "Weekly (scoped)") }
                return String(localized: "Weekly (\(name))")
            default:
                return kind.replacingOccurrences(of: "_", with: " ")
            }
        }
    }

    struct Scope: Decodable {
        let model: Name?
        let surface: Name?

        var name: String? {
            model?.display_name ?? surface?.display_name
        }
    }

    struct Name: Decodable {
        let display_name: String?
    }

    struct Spend: Decodable {
        let enabled: Bool?
        let used: Money?
        let limit: Money?
    }

    struct Money: Decodable {
        let amount_minor: Double
        let exponent: Int
        let currency: String?

        var amount: Double {
            amount_minor / pow(10, Double(exponent))
        }

        var formatted: String {
            guard let currency else {
                return amount.formatted(.number.precision(.fractionLength(exponent)))
            }
            return amount.formatted(.currency(code: currency).precision(.fractionLength(exponent)))
        }
    }

    /// The used percentage of a limit, or nil when the API did not send it.
    func percent(_ limit: Rule.Limit) -> Double? {
        switch limit {
        case .session, .weekly, .weeklyScoped:
            return limits.first { $0.kind == limit.rawValue }?.percent
        case .extra:
            guard let spend, spend.enabled == true, let used = spend.used, let cap = spend.limit, cap.amount > 0 else {
                return nil
            }
            return used.amount / cap.amount * 100
        }
    }
}

extension Usage.Limit {
    private enum CodingKeys: String, CodingKey {
        case kind, percent, resets_at, scope
    }

    // A new format of the scope must not stop the app from showing the other values.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(String.self, forKey: .kind)
        percent = try container.decodeIfPresent(Double.self, forKey: .percent)
        resets_at = try container.decodeIfPresent(String.self, forKey: .resets_at)
        scope = try? container.decodeIfPresent(Usage.Scope.self, forKey: .scope)
    }
}

extension Usage {
    private nonisolated(unsafe) static let isoParsers: [ISO8601DateFormatter] = {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return [fractional, ISO8601DateFormatter()]
    }()

    /// The time when a limit resets. The extra usage has no reset time.
    func resetDate(_ limit: Rule.Limit) -> Date? {
        Self.date(limits.first { $0.kind == limit.rawValue }?.resets_at)
    }

    /// A time of the API, for example "2026-11-14T22:20:00.123Z", with or without fractions of a second.
    static func date(_ iso: String?) -> Date? {
        guard let iso else { return nil }
        return isoParsers.lazy.compactMap { $0.date(from: iso) }.first
    }
}

// MARK: - Reset times

/// When a limit resets: the time, for example "Wed 1:00 AM", or the time left, for example "in 1 hr, 40 min".
enum ResetTime {
    static let showsTimeLeftKey = "showsTimeUntilReset"

    static func text(_ date: Date?, timeLeft: Bool, now: Date = Date()) -> String {
        guard let date else { return String(localized: "unknown") }
        if timeLeft {
            // Whole minutes, rounded up, so that the limit never resets before the time in the menu.
            let minutes = max(1, (date.timeIntervalSince(now) / 60).rounded(.up))
            let left = Duration.seconds(minutes * 60)
                .formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
            return String(localized: "in \(left)")
        }
        // The format style follows the 12- or 24-hour setting and the language of the Mac.
        if Calendar.current.isDate(date, inSameDayAs: now) {
            return date.formatted(.dateTime.hour().minute())
        }
        return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

extension Double {
    /// A percentage from 0 to 100 in the number format of the Mac, for example "42 %" in German.
    var percentText: String {
        (self / 100).formatted(.percent.precision(.fractionLength(0)))
    }
}

// MARK: - Usage API responses

/// What the app does with a response of the usage API.
enum UsageResponse {
    case usage(Usage)
    /// A temporary error, for example no network or a busy API. The app tries again after a while.
    /// The delay comes from the Retry-After header of the API, when it sends one.
    case retry(String, after: TimeInterval?)
    /// The token is not valid anymore. Claude Code renews it when it runs.
    case loginExpired
    /// An error that does not go away when the app tries again, for example an invalid response.
    case failure(String)

    static func from(status: Int, body: Data, retryAfter: String? = nil) -> Self {
        // The API sends the delay in seconds. A date in the header uses the normal delay.
        let delay = retryAfter.flatMap(TimeInterval.init)
        switch status {
        case 200:
            guard let usage = try? JSONDecoder().decode(Usage.self, from: body) else {
                return .failure(String(localized: "Invalid usage response"))
            }
            return .usage(usage)
        case 401:
            return .loginExpired
        case 429:
            return .retry(String(localized: "The usage API is busy (HTTP 429)."), after: delay)
        case 500...599:
            return .retry(String(localized: "Usage API returned HTTP \(status)"), after: delay)
        default:
            return .failure(String(localized: "Usage API returned HTTP \(status)"))
        }
    }

    /// Errors of the connection, for example when the Mac is offline, are temporary.
    static func from(error: Error) -> Self {
        .retry(String(localized: "Usage API request failed: \(error.localizedDescription)"), after: nil)
    }

    /// The delay before the next try: 1 minute, then 2, 4, 8 and so on, but not more than `limit`,
    /// so that the app never waits longer than the auto refresh interval.
    static func retryDelay(attempt: Int, limit: TimeInterval) -> TimeInterval {
        min(60 * pow(2, Double(max(attempt, 1) - 1)), limit)
    }
}
