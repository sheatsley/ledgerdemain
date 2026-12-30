import Foundation

/// What ledgerdemain remembers about its list and its reminders, so that it
/// recognizes them by identifier and not by a name or an address that anyone
/// could give theirs.
public struct OwnershipRecord: Codable, Equatable {
    /// The list's name in the settings when it was chosen.
    public var listName: String
    /// The list's identifier in Reminders.
    public var listID: String
    /// The handles of the reminders seen in the list so far, which stay
    /// ledgerdemain's when they are moved to another list.
    public var reminders: Set<String>

    public init(listName: String, listID: String, reminders: Set<String> = []) {
        self.listName = listName
        self.listID = listID
        self.reminders = reminders
    }

    /// `$XDG_STATE_HOME/ledgerdemain/reminders.json`, else
    /// `~/.local/state/ledgerdemain/reminders.json`.
    public static func defaultPath(environment: [String: String] = ProcessInfo.processInfo.environment,
                                   home: String = NSHomeDirectory()) -> String {
        let folder = (SyncRecord.defaultPath(environment: environment, home: home) as NSString).deletingLastPathComponent
        return folder + "/reminders.json"
    }

    /// Nil when there is none, or it can't be read.
    public static func load(path: String) -> OwnershipRecord? {
        FileManager.default.contents(atPath: path).flatMap { try? JSONDecoder().decode(OwnershipRecord.self, from: $0) }
    }

    public func save(path: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try encoder.encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}

/// A list in Reminders.
public struct ReminderList: Equatable {
    public var id: String
    public var name: String
    /// In the account where new lists are made.
    public var isInDefaultAccount: Bool

    public init(id: String, name: String, isInDefaultAccount: Bool) {
        self.id = id
        self.name = name
        self.isInDefaultAccount = isInDefaultAccount
    }
}

public enum ListChoice: Equatable {
    case use(id: String)
    /// No list has the name yet.
    case create
}

public struct ListError: DescribedError, Equatable {
    public var description: String
}

/// The list for ledgerdemain's reminders.
///
/// The list on record is used as long as it exists, also under another name.
/// Without a record (the first sync, or the first one of a version that keeps
/// it), a list that has the name is used only if it holds reminders for issues
/// that are waiting now, titled as ledgerdemain does; or, when ledgerdemain
/// has `synced` before, if it is in the default account and holds any
/// reminder with its address. Another list with the name may be someone
/// else's, so it is an error and nothing is written to it.
public func chooseList(named name: String, from lists: [ReminderList], existing: [ExistingReminder],
                       desired: [DesiredReminder], record: OwnershipRecord?, synced: Bool) throws -> ListChoice {
    if let record, record.listName == name, lists.contains(where: { $0.id == record.listID }) { return .use(id: record.listID) }
    let named = lists.filter { $0.name == name }
    if named.isEmpty { return .create }

    let wanted = byKey(desired)
    var own = named.filter { list in existing.contains { $0.list == list.id && isWritten($0, for: wanted) } }
    if own.isEmpty && synced {
        own = named.filter { list in list.isInDefaultAccount && existing.contains { $0.list == list.id } }
    }
    if own.count == 1 { return .use(id: own[0].id) }
    throw ListError(description: own.isEmpty
        ? "Reminders already has a list named \(name) that doesn't look like Ledgerdemain's. Rename that list, or set another name with list = \"…\" in the settings file"
        : "more than one list in Reminders is named \(name). Rename the ones Ledgerdemain shouldn't use")
}

/// The reminders that are ledgerdemain's, among all those with its address.
/// The address alone proves nothing, since anyone who shares a list can type
/// one. A reminder is ledgerdemain's when
///
/// - it is in ledgerdemain's list (`listID`; nil before there is one),
/// - it is on record, so it was in that list before, or
/// - it already says what ledgerdemain would write for its waiting issue,
///   and no other reminder of the issue is ledgerdemain's. This finds
///   reminders that were moved to another list before there was a record.
public func ownReminders(_ existing: [ExistingReminder], desired: [DesiredReminder], listID: String?,
                         record: OwnershipRecord?) -> [ExistingReminder] {
    let known = record?.reminders ?? []
    func isKnown(_ reminder: ExistingReminder) -> Bool {
        (listID != nil && reminder.list == listID) || known.contains(reminder.handle)
    }
    let taken = Set(existing.filter(isKnown).map(\.key))
    let wanted = byKey(desired)
    return existing.filter { isKnown($0) || (!taken.contains($0.key) && isWritten($0, for: wanted)) }
}

private func byKey(_ desired: [DesiredReminder]) -> [String: DesiredReminder] {
    Dictionary(desired.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
}

/// True when the reminder has the title and the link of its waiting issue.
/// The labels in its notes may have changed since.
private func isWritten(_ reminder: ExistingReminder, for wanted: [String: DesiredReminder]) -> Bool {
    guard let want = wanted[reminder.key] else { return false }
    func link(_ notes: String) -> Substring? { notes.split(separator: "\n", maxSplits: 1).first }
    return (reminder.title == want.title || reminder.title == want.sectionTitle) && link(reminder.notes) == link(want.notes)
}
