import Foundation

/// Where an issue lives: its server, `<owner>/<repo>` and number.
public struct IssueRef: Hashable {
    /// The server's address without `https://`, such as `gitea.example.com`
    /// or `github.com`.
    public var server: String
    public var owner: String
    public var repo: String
    public var number: Int

    public init(server: String, owner: String, repo: String, number: Int) {
        self.server = server
        self.owner = owner
        self.repo = repo
        self.number = number
    }

    /// The identity of the issue's reminder: `<server>/<owner>/<repo>/<number>`.
    public var key: String { "\(server)/\(owner)/\(repo)/\(number)" }

    /// Nil when `key` isn't an issue's, such as `<repo>/<ID>`, the form
    /// used when reminders came from ledger files (before 0.4).
    public init?(key: String) {
        let parts = key.split(separator: "/", omittingEmptySubsequences: false)
        // The server may have a path, so count from the end
        guard parts.count >= 4, parts.allSatisfy({ !$0.isEmpty }),
              parts[parts.count - 1].allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(parts[parts.count - 1]) else { return nil }
        self.init(server: parts.dropLast(3).joined(separator: "/"), owner: String(parts[parts.count - 3]),
                  repo: String(parts[parts.count - 2]), number: number)
    }
}

/// An issue on a Gitea server or GitHub.
public struct RemoteIssue: Equatable {
    public var ref: IssueRef
    public var title: String
    /// The issue's web page.
    public var url: String
    public var labels: [String]
    public var isOpen: Bool

    public init(ref: IssueRef, title: String, url: String, labels: [String], isOpen: Bool = true) {
        self.ref = ref
        self.title = title
        self.url = url
        self.labels = labels
        self.isOpen = isOpen
    }

    /// True while the issue should have an open reminder: it is open and has
    /// the label from the settings.
    public func isWaiting(label: String) -> Bool { isOpen && labels.contains(label) }

    /// The labels besides the one from the settings, sorted.
    public func labels(besides label: String) -> [String] { labels.filter { $0 != label }.sorted() }
}

/// What a single lookup says about an issue that the search didn't return.
public enum IssueLookup: Equatable {
    /// Open and still labeled.
    case waiting
    /// Closed, no longer labeled, deleted, or moved to another repo (where
    /// the search finds it under its new key).
    case ended
    /// Not found: the token can't see it, or its repo, any more.
    case missing
}

/// Reads the waiting issues of one source.
public protocol IssueSource {
    /// The server as reminder keys name it, such as `github.com`.
    var name: String { get }
    /// The label that marks an issue as waiting.
    var label: String { get }
    /// Every open issue with the label that the token can see, sorted by
    /// repo and number. Pull requests are left out.
    func waitingIssues() throws -> [RemoteIssue]
    /// Looks up one issue.
    func lookUp(_ ref: IssueRef) throws -> IssueLookup
}

func sortedIssues(_ found: [IssueRef: RemoteIssue]) -> [RemoteIssue] {
    found.values.sorted { ($0.ref.repo, $0.ref.owner, $0.ref.number) < ($1.ref.repo, $1.ref.owner, $1.ref.number) }
}
