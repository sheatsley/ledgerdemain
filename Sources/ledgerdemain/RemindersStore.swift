#if canImport(EventKit)
import EventKit
import Foundation
import LedgerKit

/// Reads and writes the reminders ledgerdemain manages. A reminder is
/// managed when its URL is `ledgerdemain://item/<key>`, or, in the list from
/// the settings, when the helper shortcut made it and a line of its notes is
/// that address; every other reminder is ignored.
final class RemindersStore {
    private let store = EKEventStore()
    private var reminders: [String: EKReminder] = [:]

    enum Failure: DescribedError {
        case accessDenied
        case noSource
        var description: String {
            switch self {
            case .accessDenied:
                return "no access to Reminders. Allow it in System Settings > Privacy & Security > Reminders, for Ledgerdemain or, when run from a terminal, for the terminal app"
            case .noSource:
                return "no Reminders account to create a list in"
            }
        }
    }

    static func url(forKey key: String) -> URL? {
        ReminderAddress.string(forKey: key).flatMap(URL.init(string:))
    }

    static func key(from url: URL?) -> String? {
        url.flatMap { ReminderAddress.key(from: $0.absoluteString) }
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

    /// Every managed reminder, in any list, completed or not, and those the
    /// helper shortcut made in `list` that have no URL yet.
    func managedReminders(list: String) -> [ExistingReminder] {
        var result: [ExistingReminder] = []
        for reminder in allReminders() {
            let handle = reminder.calendarItemIdentifier
            if let key = Self.key(from: reminder.url) {
                reminders[handle] = reminder
                result.append(ExistingReminder(handle: handle, key: key, title: reminder.title ?? "",
                                               notes: reminder.notes ?? "", isCompleted: reminder.isCompleted))
            } else if let key = helperKey(reminder, list: list) {
                reminders[handle] = reminder
                result.append(ExistingReminder(handle: handle, key: key, title: reminder.title ?? "",
                                               notes: ReminderAddress.notesWithoutAddress(reminder.notes ?? ""),
                                               isCompleted: reminder.isCompleted, isClaimed: false))
            }
        }
        return result
    }

    /// The key of a reminder the helper shortcut made in `list`, if it is one.
    private func helperKey(_ reminder: EKReminder, list: String) -> String? {
        guard reminder.calendar?.title == list, let notes = reminder.notes else { return nil }
        return ReminderAddress.helperKey(notes: notes)
    }

    private func allReminders() -> [EKReminder] {
        let predicate = store.predicateForReminders(in: nil)
        let done = DispatchSemaphore(value: 0)
        var all: [EKReminder] = []
        store.fetchReminders(matching: predicate) { found in
            all = found ?? []
            done.signal()
        }
        done.wait()
        return all
    }

    /// What became of a reminder offered to the helper shortcut.
    enum HelperOutcome {
        case made
        case notTried
        /// It ran and failed, perhaps after making the reminder.
        case failed
    }

    /// Applies the actions. `createInSection` is offered each new reminder
    /// first; when the helper shortcut made it, the reminder is claimed
    /// once EventKit sees it. Otherwise EventKit makes it, outside sections,
    /// unless a failed run made it after all.
    func apply(_ actions: [SyncAction], createInSection: (DesiredReminder) -> HelperOutcome = { _ in .notTried }) throws {
        var madeElsewhere: [String: DesiredReminder] = [:]
        for action in actions {
            switch action {
            case .claim(let handle, let key, let notes):
                guard let reminder = reminders[handle] else { continue }
                reminder.url = Self.url(forKey: key)
                reminder.notes = notes.isEmpty ? nil : notes
                try store.save(reminder, commit: false)
            case .create(let want):
                let list = try calendar(named: want.list)
                switch createInSection(want) {
                case .made:
                    madeElsewhere[want.key] = want
                    continue
                case .failed where helperMade(want):
                    madeElsewhere[want.key] = want
                    continue
                case .failed, .notTried:
                    break
                }
                let reminder = EKReminder(eventStore: store)
                reminder.calendar = list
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
        if !madeElsewhere.isEmpty { try claim(madeElsewhere) }
    }

    /// True when the helper shortcut has made this reminder: it is in the
    /// list, with no URL and its address in its notes.
    private func helperMade(_ want: DesiredReminder) -> Bool {
        allReminders().contains { Self.key(from: $0.url) == nil && helperKey($0, list: want.list) == want.key }
    }

    /// Gives the reminders the helper shortcut just made their URL, as the
    /// next sync would. Reminders may take a moment to show them; any not
    /// seen within a few seconds are claimed at the next sync.
    private func claim(_ made: [String: DesiredReminder]) throws {
        var waiting = made
        for attempt in 0..<5 where !waiting.isEmpty {
            if attempt > 0 { Thread.sleep(forTimeInterval: 1) }
            store.reset()
            for reminder in allReminders() where Self.key(from: reminder.url) == nil {
                guard let want = waiting.first(where: { helperKey(reminder, list: $0.value.list) == $0.key })?.value else { continue }
                reminder.url = Self.url(forKey: want.key)
                reminder.notes = ReminderAddress.notesWithoutAddress(reminder.notes ?? "").nilIfEmpty
                try store.save(reminder, commit: false)
                waiting[want.key] = nil
            }
            try store.commit()
        }
    }

    /// The reminders list with this name, created in the default account
    /// if it doesn't exist.
    private func calendar(named name: String) throws -> EKCalendar {
        if let found = store.calendars(for: .reminder).first(where: { $0.title == name }) {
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
        return calendar
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
#endif
