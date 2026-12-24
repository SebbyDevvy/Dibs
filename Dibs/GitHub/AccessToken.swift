import Foundation

/// The two kinds of token GitHub offers, and where to make them.
nonisolated enum AccessToken {
    /// What a fine-grained token may do. The names are GitHub's own, from its page about pre-filling a token.
    static let permissions = [
        "metadata": "read", "issues": "write", "pull_requests": "write", "organization_projects": "write", "issue_types": "read",
    ]

    /// Fine-grained tokens reach a single owner, so the app has to know which one.
    static func isFineGrained(_ token: String) -> Bool { token.hasPrefix("github_pat_") }

    /// - Parameter device: Such as "iPhone". GitHub wants a different name for each token.
    static func fineGrainedPage(organization: String, device: String) -> URL {
        let details = [("name", "\(AppConfig.name) on \(device)"), ("target_name", organization), ("expires_in", "90")]
        return page("personal-access-tokens/new", details + permissions.sorted { $0.key < $1.key }.map { ($0.key, $0.value) })
    }

    /// The only kind that can open projects in a personal account.
    static var classicPage: URL {
        page("tokens/new", [("description", AppConfig.name), ("scopes", AppConfig.gitHubScopes.joined(separator: ","))])
    }

    private static func page(_ path: String, _ values: [(String, String)]) -> URL {
        URL(string: "https://github.com/settings")!.appending(path: path)
            .appending(queryItems: values.map { URLQueryItem(name: $0.0, value: $0.1) })
    }
}
