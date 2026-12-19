import Foundation

/// A reminder as an issue wants it to be.
public struct DesiredReminder: Equatable {
    public var key: String
    public var list: String
    /// The title outside a section: `<repo>: <issue title>`.
    public var title: String
    public var notes: String
    /// The section the helper shortcut puts the reminder in: the repo's
    /// name. Nil for no section.
    public var section: String?
    /// The title inside the section: the issue's title alone.
    public var sectionTitle: String
    /// The issue's web page, for the helper shortcut's URL field.
    public var link: String

    public init(key: String, list: String, title: String, notes: String, section: String? = nil,
                sectionTitle: String? = nil, link: String = "") {
        self.key = key
        self.list = list
        self.title = title
        self.notes = notes
        self.section = section
        self.sectionTitle = sectionTitle ?? title
        self.link = link
    }

    /// The reminder for a waiting issue, in the repo's section and titled
    /// with the issue's title when the helper shortcut creates it, and
    /// titled `<repo>: <issue title>` otherwise, so a repo's issues sort
    /// together in the list. The notes hold the link to the issue, then its
    /// other labels as hashtags (`#decide`); EventKit can't set real
    /// Reminders tags.
    public init(_ issue: RemoteIssue, label: String, list: String) {
        let tags = issue.labels(besides: label).map { "#" + $0.filter { !$0.isWhitespace && $0 != "#" } }.filter { $0 != "#" }
        self.init(key: issue.ref.key, list: list, title: "\(issue.ref.repo): \(issue.title)",
                  notes: issue.url + (tags.isEmpty ? "" : "\n\n" + tags.joined(separator: " ")),
                  section: issue.ref.repo, sectionTitle: issue.title, link: issue.url)
    }

    /// This reminder with the title in the form `existing` has. EventKit
    /// can't tell whether a reminder is in a section, so its title tells:
    /// one titled `<repo>: …` was made outside a section and keeps the
    /// prefix, any other one was made by the helper shortcut and goes without.
    public func titled(like existing: String) -> DesiredReminder {
        var want = self
        if existing == title || existing == sectionTitle {
            want.title = existing
        } else if let section, !existing.hasPrefix(section + ": ") {
            want.title = sectionTitle
        }
        return want
    }

    /// What the helper shortcut gets, as JSON: `list`, `section`, `title`,
    /// `notes` and `url`. The notes end with the reminder's
    /// `ledgerdemain://item/` address, which tells the next sync which
    /// reminder the shortcut made (see `ReminderAddress.helperKey(notes:)`). Nil without a
    /// section.
    public func helperInput() -> Data? {
        guard let section, let address = ReminderAddress.string(forKey: key) else { return nil }
        let input = ["list": list, "section": section, "title": sectionTitle,
                     "notes": notes.isEmpty ? address : notes + "\n\n" + address, "url": link]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(input)
    }
}

/// A reminder's identity in Reminders: the URL `ledgerdemain://item/<key>`.
public enum ReminderAddress {
    public static let prefix = "ledgerdemain://item/"
    private static let keyCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~/"))

    public static func string(forKey key: String) -> String? {
        key.addingPercentEncoding(withAllowedCharacters: keyCharacters).map { prefix + $0 }
    }

    /// The key in an address, or nil if it isn't one of ledgerdemain's.
    public static func key(from address: String) -> String? {
        guard address.hasPrefix(prefix) else { return nil }
        return String(address.dropFirst(prefix.count)).removingPercentEncoding
    }

    /// The key of a reminder that the helper shortcut made and ledgerdemain
    /// hasn't given its URL yet: a line of its notes is its address.
    public static func helperKey(notes: String) -> String? {
        for line in notes.split(separator: "\n", omittingEmptySubsequences: true).reversed() {
            let line = line.trimmingCharacters(in: .whitespaces)
            if let key = key(from: line), !key.isEmpty { return key }
        }
        return nil
    }

    /// The notes without the address lines the helper shortcut was given.
    public static func notesWithoutAddress(_ notes: String) -> String {
        let lines = notes.components(separatedBy: "\n").filter { key(from: $0.trimmingCharacters(in: .whitespaces)) == nil }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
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
    /// False for a reminder the helper shortcut made that doesn't have its
    /// URL yet. Its key comes from its notes, and `notes` leaves the address
    /// out.
    public var isClaimed: Bool

    public init(handle: String, key: String, title: String, notes: String, isCompleted: Bool, isClaimed: Bool = true) {
        self.handle = handle
        self.key = key
        self.title = title
        self.notes = notes
        self.isCompleted = isCompleted
        self.isClaimed = isClaimed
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
    /// Gives a reminder that the helper shortcut made its URL, and takes
    /// the address out of its notes.
    case claim(handle: String, key: String, notes: String)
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
/// - Reminders the helper shortcut made are claimed first: they get their URL.
/// - Waiting issues with no reminder get one.
/// - Open reminders whose issue changed are updated. A reminder keeps the
///   form of title it has, with or without `<repo>: ` (see
///   `DesiredReminder.titled(like:)`).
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

    var actions: [SyncAction] = existing.filter { !$0.isClaimed }.map { .claim(handle: $0.handle, key: $0.key, notes: $0.notes) }
    for want in desired {
        let matches = byKey[want.key] ?? []
        if matches.isEmpty {
            actions.append(.create(want))
        } else if let open = matches.first(where: { !$0.isCompleted }) {
            let want = want.titled(like: open.title)
            if open.title != want.title || open.notes != want.notes { actions.append(.update(handle: open.handle, want)) }
        } else if matches.allSatisfy(\.hasEnded) {
            actions.append(.reopen(handle: matches[0].handle, want.titled(like: matches[0].title)))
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
