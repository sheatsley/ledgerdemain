import Foundation

/// The list ledgerdemain remembers as its own, so that it recognizes it by
/// identifier and not by a name that anyone could give theirs.
public struct OwnershipRecord: Codable, Equatable {
    /// The list's name in the settings when it was chosen.
    public var listName: String
    /// The list's identifier in Reminders; nil while there is no list yet.
    public var listID: String?

    public init(listName: String, listID: String?) {
        self.listName = listName
        self.listID = listID
    }

    /// `$XDG_STATE_HOME/ledgerdemain/reminders.json`, else
    /// `~/.local/state/ledgerdemain/reminders.json`.
    public static func defaultPath(environment: [String: String] = ProcessInfo.processInfo.environment,
                                   home: String = NSHomeDirectory()) -> String {
        let folder = (SyncRecord.defaultPath(environment: environment, home: home) as NSString).deletingLastPathComponent
        return folder + "/reminders.json"
    }

    /// Nil only when there has never been one. One that can't be read knows
    /// no list.
    public static func load(path: String) -> OwnershipRecord? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return FileManager.default.contents(atPath: path).flatMap { try? JSONDecoder().decode(OwnershipRecord.self, from: $0) }
            ?? OwnershipRecord(listName: "", listID: nil)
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
    public var account: String

    public init(id: String, name: String, isInDefaultAccount: Bool, account: String = "") {
        self.id = id
        self.name = name
        self.isInDefaultAccount = isInDefaultAccount
        self.account = account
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
/// Otherwise ledgerdemain makes a new list, unless one has the name already:
/// that may be someone else's, so it is an error until the user says it is
/// ledgerdemain's (`ledgerdemain use-list`) or renames it.
///
/// Only the first sync after the update from a version that kept no record
/// (`updating`) looks for the list that version made: one with the name that
/// holds reminders for issues that are waiting now, titled as ledgerdemain
/// does, or else one in the default account that holds any reminder with
/// ledgerdemain's address.
public func chooseList(named name: String, from lists: [ReminderList], existing: [ExistingReminder],
                       desired: [DesiredReminder], record: OwnershipRecord?, updating: Bool) throws -> ListChoice {
    let named = lists.filter { $0.name == name }
    if let record, let own = lists.first(where: { $0.id == record.listID }), record.listName == name || own.name == name {
        return .use(id: own.id)
    }
    if named.isEmpty { return .create }

    if updating && record == nil {
        let wanted = byKey(desired)
        var own = named.filter { list in existing.contains { $0.list == list.id && isWritten($0, for: wanted) } }
        if own.isEmpty {
            own = named.filter { list in list.isInDefaultAccount && existing.contains { $0.list == list.id } }
        }
        if own.count == 1 { return .use(id: own[0].id) }
    }
    throw ListError(description: "Reminders already has a list named \(name), and Ledgerdemain doesn't know whether it is its own. If it is, run \"ledgerdemain use-list\" in a terminal; if not, rename that list, or set another name with list = \"…\" in the settings file")
}

/// The reminders that are ledgerdemain's, among all those with its address:
/// the ones in its list (nil before there is one). The address alone proves
/// nothing, since anyone who shares a list can type one.
public func ownReminders(_ existing: [ExistingReminder], listID: String?) -> [ExistingReminder] {
    guard let listID else { return [] }
    return existing.filter { $0.list == listID }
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
