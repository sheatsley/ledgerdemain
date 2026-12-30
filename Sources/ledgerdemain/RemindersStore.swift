#if canImport(EventKit)
import EventKit
import Foundation
import LedgerKit
import ReminderKitBridge

/// Reads and writes the reminders ledgerdemain manages. Only those whose URL
/// is `ledgerdemain://item/<key>` are read; which of them are ledgerdemain's
/// is for LedgerKit to say (`ownReminders`). Sections go through
/// `ReminderKitBridge`.
final class RemindersStore {
    static let urlPrefix = "ledgerdemain://item/"
    private static let keyCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~/"))

    private let store = EKEventStore()
    private var reminders: [String: EKReminder] = [:]
    /// The identifier of the list new reminders go to; nil until it exists.
    /// `apply` creates it.
    var listID: String?

    enum Failure: DescribedError {
        case accessDenied
        case noSource
        case notFound
        case noList(String)
        var description: String {
            switch self {
            case .notFound:
                return "the reminder isn't in Reminders any more"
            case .noList(let id):
                return "Ledgerdemain's list (\(id)) isn't in Reminders any more"
            case .accessDenied:
                return "no access to Reminders. Allow it in System Settings > Privacy & Security > Reminders, for Ledgerdemain or, when run from a terminal, for the terminal app"
            case .noSource:
                return "no Reminders account to create a list in"
            }
        }
    }

    /// True when this macOS has the parts of ReminderKit that sections need.
    static var sectionsAvailable: Bool { LDRSections.isAvailable }

    /// True when this macOS can also order sections.
    static var sectionOrderAvailable: Bool { LDRSections.canOrderSections }

    static func url(forKey key: String) -> URL? {
        URL(string: urlPrefix + (key.addingPercentEncoding(withAllowedCharacters: keyCharacters) ?? key))
    }

    static func key(from url: URL?) -> String? {
        guard let s = url?.absoluteString, s.hasPrefix(urlPrefix) else { return nil }
        return String(s.dropFirst(urlPrefix.count)).removingPercentEncoding
    }

    /// True when the user has refused Reminders access (or a policy has).
    static var isDenied: Bool {
        [.denied, .restricted].contains(EKEventStore.authorizationStatus(for: .reminder))
    }

    /// Whether ledgerdemain may use Reminders, for `status`.
    static func accessDescription() -> String {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if #available(macOS 14.0, *) {
            switch status {
            case .fullAccess: return "allowed"
            case .writeOnly: return "write only (needs full access)"
            default: break
            }
        }
        switch status {
        case .notDetermined: return "not asked yet (the first sync asks)"
        case .denied: return "denied (allow in System Settings > Privacy & Security > Reminders)"
        case .restricted: return "restricted"
        default: return "allowed"
        }
    }

    /// Asks for full access to Reminders; macOS prompts the first time.
    func requestAccess() throws {
        let done = DispatchSemaphore(value: 0)
        var granted = false
        var failure: Error?
        let completion: (Bool, Error?) -> Void = { ok, error in
            granted = ok
            failure = error
            done.signal()
        }
        if #available(macOS 14.0, *) {
            store.requestFullAccessToReminders(completion: completion)
        } else {
            store.requestAccess(to: .reminder, completion: completion)
        }
        done.wait()
        if let failure { throw failure }
        if !granted { throw Failure.accessDenied }
    }

    /// Every reminders list.
    func lists() -> [ReminderList] {
        let account = store.defaultCalendarForNewReminders()?.source?.sourceIdentifier
        return store.calendars(for: .reminder).map {
            ReminderList(id: $0.calendarIdentifier, name: $0.title, isInDefaultAccount: account != nil && $0.source?.sourceIdentifier == account,
                         account: $0.source?.title ?? "")
        }
    }

    /// Every reminder with ledgerdemain's address, in any list, completed or
    /// not.
    func addressedReminders() -> [ExistingReminder] {
        let predicate = store.predicateForReminders(in: nil)
        let done = DispatchSemaphore(value: 0)
        var all: [EKReminder] = []
        store.fetchReminders(matching: predicate) { found in
            all = found ?? []
            done.signal()
        }
        done.wait()
        var result: [ExistingReminder] = []
        for reminder in all {
            guard let key = Self.key(from: reminder.url) else { continue }
            let handle = reminder.calendarItemIdentifier
            reminders[handle] = reminder
            result.append(ExistingReminder(handle: handle, key: key, title: reminder.title ?? "",
                                           notes: reminder.notes ?? "", isCompleted: reminder.isCompleted,
                                           list: reminder.calendar?.calendarIdentifier ?? ""))
        }
        return result
    }

    func apply(_ actions: [SyncAction]) throws {
        for action in actions {
            switch action {
            case .create(let want):
                let reminder = EKReminder(eventStore: store)
                reminder.calendar = try list(named: want.list)
                reminder.title = want.title
                reminder.notes = want.notes.isEmpty ? nil : want.notes
                reminder.url = Self.url(forKey: want.key)
                try store.save(reminder, commit: false)
            case .update(let handle, let want):
                guard let reminder = reminders[handle] else { continue }
                reminder.title = want.title
                reminder.notes = want.notes.isEmpty ? nil : want.notes
                try store.save(reminder, commit: false)
            case .reopen(let handle, let want):
                guard let reminder = reminders[handle] else { continue }
                reminder.isCompleted = false
                reminder.title = want.title
                reminder.notes = want.notes.isEmpty ? nil : want.notes
                try store.save(reminder, commit: false)
            case .complete(let handle, _, _, let notes):
                guard let reminder = reminders[handle] else { continue }
                if !reminder.isCompleted { reminder.isCompleted = true }
                reminder.notes = notes
                try store.save(reminder, commit: false)
            }
        }
        try store.commit()
    }

    /// Sets the titles of reminders that were put in their section.
    func retitle(_ titles: [String: String]) throws {
        guard !titles.isEmpty else { return }
        for (handle, title) in titles {
            guard let reminder = reminders[handle] else { continue }
            reminder.title = title
            try store.save(reminder, commit: false)
        }
        try store.commit()
    }

    /// Ledgerdemain's list, created in the default account with this name if
    /// there is none yet.
    private func list(named name: String) throws -> EKCalendar {
        if let listID {
            guard let found = ownList else { throw Failure.noList(listID) }
            return found
        }
        guard let source = store.defaultCalendarForNewReminders()?.source
            ?? store.sources.first(where: { $0.sourceType == .local }) else {
            throw Failure.noSource
        }
        let calendar = EKCalendar(for: .reminder, eventStore: store)
        calendar.title = name
        calendar.source = source
        try store.saveCalendar(calendar, commit: true)
        listID = calendar.calendarIdentifier
        return calendar
    }

    private var ownList: EKCalendar? {
        listID.flatMap { id in store.calendars(for: .reminder).first { $0.calendarIdentifier == id } }
    }
}

/// Sections through Apple's private ReminderKit (`ReminderKitBridge`).
/// EventKit's identifiers are ReminderKit's: a reminder's handle (its
/// `calendarItemIdentifier`) and its list's `calendarIdentifier`.
extension RemindersStore: SectionStore {
    func sectionName(ofReminder handle: String) throws -> String {
        try LDRSections.sectionName(forReminder: handle)
    }

    func place(reminder handle: String, inSection name: String) throws {
        guard let list = reminders[handle]?.calendar?.calendarIdentifier else { throw Failure.notFound }
        try LDRSections.assignReminder(handle, toSection: name, inList: list)
    }
}
extension RemindersStore: SectionOrderStore {
    func sections(inList name: String) throws -> [ListSection] {
        guard let list = ownList else { return [] }
        return try LDRSections.sections(inList: list.calendarIdentifier).map { ListSection(id: $0.identifier, name: $0.name) }
    }

    func orderSections(inList name: String, ids: [String]) throws {
        guard let list = ownList else { throw Failure.noList(name) }
        try LDRSections.orderSections(inList: list.calendarIdentifier, identifiers: ids)
    }
}
#endif
