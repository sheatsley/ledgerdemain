import Foundation

/// Counts for the menu bar app's status lines.
public struct Summary: Equatable {
    /// Open items across every synced ledger (one per reminder).
    public var openItems: Int
    /// Synced ledgers with at least one open item.
    public var reposWaiting: Int
    /// Ledgers found but skipped, such as one with no heading.
    public var skipped: Int
    /// Warnings across every ledger, skipped ones included.
    public var warnings: Int

    public init(_ loaded: [LoadedLedger]) {
        let synced = loaded.filter(\.isSynced)
        openItems = synced.reduce(0) { $0 + $1.reminders.count }
        reposWaiting = synced.filter { !$0.reminders.isEmpty }.count
        skipped = loaded.count - synced.count
        warnings = loaded.reduce(0) { $0 + $1.warnings.count }
    }

    /// "Nothing waiting on you", or "12 items waiting in 5 repos".
    public var headline: String {
        guard openItems > 0 else { return "Nothing waiting on you" }
        return "\(plural(openItems, "item")) waiting in \(plural(reposWaiting, "repo"))"
    }
}

public func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
