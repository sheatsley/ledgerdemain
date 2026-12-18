import Foundation

/// How much is waiting, for the menu's first line.
public struct Summary: Codable, Equatable {
    public var issues: Int
    /// Repos with at least one waiting issue.
    public var repos: Int

    public init(_ waiting: [RemoteIssue]) {
        issues = waiting.count
        repos = Set(waiting.map { "\($0.ref.server)/\($0.ref.owner)/\($0.ref.repo)" }).count
    }

    /// "Nothing waiting on you", or "12 issues waiting in 5 repos".
    public var headline: String {
        guard issues > 0 else { return "Nothing waiting on you" }
        return "\(plural(issues, "issue")) waiting in \(plural(repos, "repo"))"
    }
}

public func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
