import Foundation

/// A reminder as an issue wants it to be.
public struct DesiredReminder: Equatable {
    public var key: String
    public var list: String
    public var title: String
    public var notes: String

    public init(key: String, list: String, title: String, notes: String) {
        self.key = key
        self.list = list
        self.title = title
        self.notes = notes
    }

    /// The reminder for a waiting issue, titled `<repo>: <issue title>` so a
    /// repo's issues sort together in the list. The notes hold the link to
    /// the issue, then its other labels as hashtags (`#decide`); EventKit
    /// can't set real Reminders tags.
    public init(_ issue: RemoteIssue, label: String, list: String) {
        let tags = issue.labels(besides: label).map { "#" + $0.filter { !$0.isWhitespace && $0 != "#" } }.filter { $0 != "#" }
        self.init(key: issue.ref.key, list: list, title: "\(issue.ref.repo): \(issue.title)",
                  notes: issue.url + (tags.isEmpty ? "" : "\n\n" + tags.joined(separator: " ")))
    }
}

/// A reminder that ledgerdemain created earlier, as Reminders has it now.
public struct ExistingReminder: Equatable {
    /// The last line of the notes once the issue stopped waiting. It tells a
    /// reminder whose issue ended, and may come back, from one that the user
    /// completed while the issue is still waiting.
    public static let endedMark = "No longer waiting on you."

    /// Opaque handle the store uses to find the reminder again.
    public var handle: String
    public var key: String
    public var title: String
    public var notes: String
    public var isCompleted: Bool

    public init(handle: String, key: String, title: String, notes: String, isCompleted: Bool) {
        self.handle = handle
        self.key = key
        self.title = title
        self.notes = notes
        self.isCompleted = isCompleted
    }

    /// True once ledgerdemain has completed this reminder for good reason
    /// and noted it.
    var hasEnded: Bool { isCompleted && notes.hasSuffix(Self.endedMark) }

    var endedNotes: String {
        if notes.hasSuffix(Self.endedMark) { return notes }
        return notes.isEmpty ? Self.endedMark : notes + "\n\n" + Self.endedMark
    }
}

public enum SyncAction: Equatable {
    case create(DesiredReminder)
    case update(handle: String, DesiredReminder)
    case reopen(handle: String, DesiredReminder)
    case complete(handle: String, key: String, title: String, notes: String)
}

/// The issues to look up one by one before planning: those that have a
/// reminder but were not among the waiting ones. A reminder is completed only
/// when its own issue says so, so a search that comes back short (a token
/// with less access, say) completes nothing. Excluded repos, and servers other
/// than `server`, are left alone.
public func issuesToLookUp(on server: String, waiting: [RemoteIssue], existing: [ExistingReminder], exclude: [String]) -> [IssueRef] {
    let found = Set(waiting.map(\.ref))
    var seen = Set<IssueRef>()
    return existing.compactMap { reminder in
        guard !reminder.hasEnded, let ref = IssueRef(key: reminder.key), ref.server == server, !found.contains(ref),
              !isExcluded(ref, exclude), seen.insert(ref).inserted else { return nil }
        return ref
    }
}

/// True when `exclude` lists the repo, as `<repo>` or `<owner>/<repo>`.
public func isExcluded(_ ref: IssueRef, _ exclude: [String]) -> Bool {
    exclude.contains(ref.repo) || exclude.contains("\(ref.owner)/\(ref.repo)")
}

/// Works out what to change in Reminders.
///
/// - Waiting issues with no reminder get one.
/// - Open reminders whose issue changed are updated.
/// - Reminders whose issue is in `ended` (closed, or no longer labeled) are
///   completed and marked. One that the user had already completed is only marked.
/// - A marked reminder whose issue is waiting again is reopened. One that
///   the user completed while its issue is still waiting stays completed.
/// - Open reminders made from ledger files (before 0.4) are completed, but
///   only once at least one issue was found, so a server with nothing to show
///   can't clear the list.
/// - Reminders ledgerdemain did not create are never passed in, so never
///   touched.
public func planSync(desired: [DesiredReminder], existing: [ExistingReminder], ended: Set<IssueRef>) -> [SyncAction] {
    var byKey: [String: [ExistingReminder]] = [:]
    for reminder in existing { byKey[reminder.key, default: []].append(reminder) }

    var actions: [SyncAction] = []
    for want in desired {
        let matches = byKey[want.key] ?? []
        if matches.isEmpty {
            actions.append(.create(want))
        } else if let open = matches.first(where: { !$0.isCompleted }) {
            if open.title != want.title || open.notes != want.notes { actions.append(.update(handle: open.handle, want)) }
        } else if matches.allSatisfy(\.hasEnded) {
            actions.append(.reopen(handle: matches[0].handle, want))
        }
    }
    let wanted = Set(desired.map(\.key))
    for reminder in existing where !wanted.contains(reminder.key) && !reminder.hasEnded {
        if let ref = IssueRef(key: reminder.key) {
            guard ended.contains(ref) else { continue }
        } else {
            guard !reminder.isCompleted, !desired.isEmpty else { continue }
        }
        actions.append(.complete(handle: reminder.handle, key: reminder.key, title: reminder.title, notes: reminder.endedNotes))
    }
    return actions
}
