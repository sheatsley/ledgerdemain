import Foundation
import Testing
@testable import LedgerKit

struct OwnershipTests {
    func want(_ number: Int, _ title: String = "T", labels: [String] = ["l"]) -> DesiredReminder {
        let ref = IssueRef(server: "g.example", owner: "me", repo: "gtok", number: number)
        return DesiredReminder(RemoteIssue(ref: ref, title: title, url: "https://g.example/me/gtok/issues/\(number)", labels: labels),
                               label: "l", list: "L")
    }

    /// A reminder in `list` as ledgerdemain writes it, once in its section.
    func have(_ handle: String, _ number: Int, _ title: String = "T", list: String, done: Bool = false) -> ExistingReminder {
        let want = want(number, title)
        return ExistingReminder(handle: handle, key: want.key, title: want.sectionTitle, notes: want.notes, isCompleted: done, list: list)
    }

    /// One that someone else made up for an issue.
    func forged(_ handle: String, _ number: Int, list: String) -> ExistingReminder {
        ExistingReminder(handle: handle, key: want(number).key, title: "gtok: x", notes: "", isCompleted: false, list: list)
    }

    let own = ReminderList(id: "own", name: "L", isInDefaultAccount: true)
    let other = ReminderList(id: "other", name: "L", isInDefaultAccount: true)
    let elsewhere = ReminderList(id: "elsewhere", name: "L", isInDefaultAccount: false)

    func choose(_ lists: [ReminderList], _ existing: [ExistingReminder] = [], desired: [DesiredReminder] = [],
                record: OwnershipRecord? = nil, updating: Bool = false) throws -> ListChoice {
        try chooseList(named: "L", from: lists, existing: existing, desired: desired, record: record, updating: updating)
    }

    // MARK: - The list

    @Test func usesTheListOnRecord() throws {
        let record = OwnershipRecord(listName: "L", listID: "own")
        var renamed = own
        renamed.name = "Issues"
        #expect(try choose([other, own], record: record) == .use(id: "own"))
        #expect(try choose([other, renamed], record: record) == .use(id: "own"))
        // Renamed in Reminders and in the settings
        #expect(try chooseList(named: "Issues", from: [renamed], existing: [], desired: [], record: record, updating: false) == .use(id: "own"))
        // Deleted, or another name in the settings
        #expect(try choose([], record: record) == .create)
        #expect(try chooseList(named: "M", from: [own], existing: [], desired: [], record: record, updating: false) == .create)
    }

    @Test func findsTheListOfAVersionWithoutARecord() throws {
        #expect(try choose([], updating: true) == .create)
        // By a waiting issue's reminder, whatever else has the name
        #expect(try choose([other, elsewhere, own], [have("h", 1, list: "own"), forged("f", 1, list: "other")],
                           desired: [want(1)], updating: true) == .use(id: "own"))
        // With nothing waiting, by its older reminders
        #expect(try choose([own], [have("h", 1, list: "own", done: true)], updating: true) == .use(id: "own"))
    }

    @Test func asksAboutAListThatMayNotBeItsOwn() {
        let real = [have("h", 1, list: "own")]
        // Never synced here: a new Mac, or somebody else's list
        #expect(throws: ListError.self) { try choose([own], real, desired: [want(1)]) }
        // A record that knows no list, or one that is gone, ends the search by content
        for record in [OwnershipRecord(listName: "L", listID: nil), OwnershipRecord(listName: "L", listID: "gone"),
                       OwnershipRecord(listName: "M", listID: "gone")] {
            #expect(throws: ListError.self) { try choose([own], real, desired: [want(1)], record: record, updating: true) }
        }
        #expect(throws: ListError.self) { try choose([other], updating: true) }
        #expect(throws: ListError.self) { try choose([elsewhere], [forged("f", 1, list: "elsewhere")], updating: true) }
        #expect(throws: ListError.self) {
            try choose([own, other], [have("a", 1, list: "own"), have("b", 1, list: "other")], desired: [want(1)], updating: true)
        }
    }

    // MARK: - The reminders

    @Test func onlyThoseInItsListAreItsOwn() {
        let existing = [have("in-list", 1, "Old title", list: "own"), have("moved", 2, list: "x"), forged("forged", 3, list: "x")]
        let mine = ownReminders(existing, listID: "own")
        #expect(mine.map(\.handle) == ["in-list"])
        #expect(ownReminders(existing, listID: nil).isEmpty)

        // The issue behind another one gets its own reminder, and a reminder
        // elsewhere for an issue that isn't waiting isn't even looked up
        #expect(planSync(desired: [want(2), want(3)], existing: mine, ended: []) == [.create(want(2)), .create(want(3))])
        #expect(issuesToLookUp(on: "g.example", waiting: [], existing: mine, exclude: []).map(\.number) == [1])
    }

    @Test func record() throws {
        let folder = NSTemporaryDirectory() + "ledgerdemain-" + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let record = OwnershipRecord(listName: "L", listID: "own")
        try record.save(path: folder + "/state/reminders.json")
        #expect(OwnershipRecord.load(path: folder + "/state/reminders.json") == record)
        #expect(OwnershipRecord.load(path: folder + "/none.json") == nil)
        // One that can't be read isn't the same as none
        try Data("x".utf8).write(to: URL(fileURLWithPath: folder + "/broken.json"))
        #expect(OwnershipRecord.load(path: folder + "/broken.json") == OwnershipRecord(listName: "", listID: nil))
        #expect(OwnershipRecord.defaultPath(environment: ["XDG_STATE_HOME": "/s"], home: "/h") == "/s/ledgerdemain/reminders.json")
    }
}
