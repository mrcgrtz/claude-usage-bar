import Foundation

// MARK: - Credentials

/// The login of Claude Code, from the "Claude Code-credentials" item in the Keychain.
struct Credentials: Equatable {
    let accessToken: String
    /// Claude Code renews the token when it runs. Older items have no expiry date.
    let expiresAt: Date?

    /// Reads the JSON of the Keychain item. The expiry date is in milliseconds since 1970.
    init?(json: Data) {
        let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any]
        guard let oauth = object?["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty
        else { return nil }
        accessToken = token
        expiresAt = (oauth["expiresAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
    }

    func isExpired(now: Date = Date()) -> Bool {
        expiresAt.map { $0 <= now } ?? false
    }

    static let expiredMessage = String(localized: "Your Claude Code login expired. Run claude to renew it.")
}
