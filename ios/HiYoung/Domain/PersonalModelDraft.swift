import Foundation

/// Values shown in the personal model editor, whether or not they have been saved.
struct PersonalModelDraft: Equatable, Sendable {
    var base: String
    var model: String
    var key: String
    var vision: Bool = false
    var effort: PersonalEffort = .automatic
    /// Name shown in the saved profile list. Empty keeps the default, which is the server host.
    var profileName: String = ""
    /// True when the key was typed or pasted during this edit instead of being loaded from a saved profile.
    var keyWasReentered: Bool = false
}

/// Result of the personal model connection test, shown under the editor's Test button.
struct PersonalConnectionResult: Equatable, Sendable {
    let ok: Bool
    /// Localized and safe to display: it never contains the API key.
    let message: String
}

/// A saved secret belongs to the server origin it was entered for. `scheme://host:port` is the
/// boundary: another path on the same origin is the same server, another port or scheme is not.
enum CredentialOrigin {
    static func of(_ address: String) -> String? {
        guard let url = try? Server.address(address, allowPath: true) else { return nil }
        return of(url)
    }

    static func of(_ url: URL) -> String {
        let scheme = url.scheme?.lowercased() ?? ""
        let port = url.port ?? (scheme == "https" ? 443 : 80)
        return "\(scheme)://\(url.host()?.lowercased() ?? ""):\(port)"
    }

    /// True when both addresses are valid and name the same origin.
    static func isSameOrigin(_ lhs: String, _ rhs: String) -> Bool {
        guard let lhs = of(lhs), let rhs = of(rhs) else { return false }
        return lhs == rhs
    }
}

enum PersonalProfileName {
    static let maxLength = 40

    /// Collapses line breaks and bounds the length so the name stays on one row.
    static func clean(_ raw: String) -> String {
        let collapsed = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmed
        return String(collapsed.prefix(maxLength)).trimmed
    }
}
