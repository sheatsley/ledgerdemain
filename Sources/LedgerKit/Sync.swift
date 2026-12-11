import Foundation

/// A reminder as a ledger item wants it to be.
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
}

/// A reminder that ledgerdemain created earlier, as Reminders has it now.
public struct ExistingReminder: Equatable {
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
}

public enum SyncAction: Equatable {
    case create(DesiredReminder)
    case update(handle: String, DesiredReminder)
    case complete(handle: String, key: String, title: String)
}

/// The identity of an item: `<project>/<ID>` when it has an ID, otherwise
/// `<project>/#<hash of project and title>`.
public func itemKey(project: String, item: LedgerItem) -> String {
    if let id = item.id { return "\(project)/\(id)" }
    return "\(project)/#\(fnv1a64(project + "\n" + item.title))"
}

/// The project part of a key.
public func project(ofKey key: String) -> String {
    String(key.prefix(while: { $0 != "/" }))
}

/// 64-bit FNV-1a as 16 hex digits. Stable across runs and platforms,
/// unlike `Hasher`.
public func fnv1a64(_ text: String) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in text.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 0x0000_0100_0000_01b3
    }
    let hex = String(hash, radix: 16)
    return String(repeating: "0", count: 16 - hex.count) + hex
}

/// The reminder's notes: the item's notes, then its kind as a hashtag
/// (`#Check`). EventKit can't set real Reminders tags.
public func reminderNotes(for item: LedgerItem) -> String {
    var parts: [String] = []
    if !item.notes.isEmpty { parts.append(item.notes) }
    if let kind = item.kind {
        let tag = kind.filter { !$0.isWhitespace && $0 != "#" }
        if !tag.isEmpty { parts.append("#" + tag) }
    }
    return parts.joined(separator: "\n\n")
}

/// The reminders that one ledger's open items call for, titled
/// `<project>: <item title>` so a project's items sort together in the
/// list. Items whose key repeats an earlier item's are dropped with a
/// warning.
public func desiredReminders(for ledger: Ledger, project: String, list: String) -> (reminders: [DesiredReminder], warnings: [String]) {
    var seen: [String: Int] = [:]
    var reminders: [DesiredReminder] = []
    var warnings: [String] = []
    for item in ledger.openItems {
        let key = itemKey(project: project, item: item)
        if let line = seen[key] {
            warnings.append("line \(item.line): same title as line \(line); not synced (give one an ID)")
            continue
        }
        seen[key] = item.line
        reminders.append(DesiredReminder(key: key, list: list, title: "\(project): \(item.title)", notes: reminderNotes(for: item)))
    }
    return (reminders, warnings)
}

/// Works out what to change in Reminders.
///
/// - Open items with no reminder are created.
/// - Open reminders whose item changed are updated.
/// - Open reminders whose item left the ledger (checked off or removed)
///   are completed, but only for projects in `syncedProjects`: a ledger
///   that could not be read, or lost its heading, completes nothing.
/// - A reminder completed in Reminders stays completed while its item is
///   still open in the ledger; it is not recreated or reopened.
/// - Reminders ledgerdemain did not create are never passed in, so never
///   touched.
public func planSync(desired: [DesiredReminder], existing: [ExistingReminder], syncedProjects: Set<String>) -> [SyncAction] {
    var byKey: [String: [ExistingReminder]] = [:]
    for reminder in existing { byKey[reminder.key, default: []].append(reminder) }

    var actions: [SyncAction] = []
    var wanted = Set<String>()
    for want in desired {
        wanted.insert(want.key)
        let matches = byKey[want.key] ?? []
        if matches.isEmpty {
            actions.append(.create(want))
        } else if let open = matches.first(where: { !$0.isCompleted }),
                  open.title != want.title || open.notes != want.notes {
            actions.append(.update(handle: open.handle, want))
        }
    }
    for reminder in existing where !reminder.isCompleted && !wanted.contains(reminder.key) {
        if syncedProjects.contains(project(ofKey: reminder.key)) {
            actions.append(.complete(handle: reminder.handle, key: reminder.key, title: reminder.title))
        }
    }
    return actions
}
