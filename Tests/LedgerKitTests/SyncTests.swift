import Foundation
import Testing
@testable import LedgerKit

struct SyncTests {
    func issue(_ number: Int, _ title: String = "T", labels: [String] = ["waiting-on-me"]) -> RemoteIssue {
        RemoteIssue(ref: ref(number), title: title, url: "https://g.example/me/gtok/issues/\(number)", labels: labels)
    }

    func ref(_ number: Int, repo: String = "gtok") -> IssueRef { IssueRef(server: "g.example", owner: "me", repo: repo, number: number) }

    func want(_ number: Int, _ title: String = "T") -> DesiredReminder { DesiredReminder(issue(number, title), label: "waiting-on-me", list: "L") }

    func have(_ handle: String, _ number: Int, _ title: String = "T", done: Bool = false, ended: Bool = false) -> ExistingReminder {
        let want = want(number, title)
        let notes = want.notes + (ended ? "\n\n" + ExistingReminder.endedMark : "")
        return ExistingReminder(handle: handle, key: want.key, title: want.title, notes: notes, isCompleted: done)
    }

    func complete(_ reminder: ExistingReminder) -> SyncAction {
        .complete(handle: reminder.handle, key: reminder.key, title: reminder.title, notes: reminder.endedNotes)
    }

    @Test func reminderForIssue() {
        #expect(DesiredReminder(issue(3, "Pick `a` logo"), label: "waiting-on-me", list: "L")
            == DesiredReminder(key: "g.example/me/gtok/3", list: "L", title: "gtok: Pick `a` logo", notes: "https://g.example/me/gtok/issues/3",
                               section: "gtok", sectionTitle: "Pick `a` logo"))
        let tagged = DesiredReminder(issue(3, labels: ["waiting-on-me", "needs merge", "decide"]), label: "waiting-on-me", list: "L")
        #expect(tagged.notes == "https://g.example/me/gtok/issues/3\n\n#decide #needsmerge")
    }

    @Test func plan() {
        let existing = [
            have("h2", 2),
            have("h3", 3, "Original"),
            have("h4", 4, done: true),
            have("h5", 5),
            have("h6", 6, done: true),
            have("h7", 7, done: true, ended: true),
            have("h8", 8),
            have("h9", 9, done: true, ended: true),
        ]
        let actions = planSync(desired: [want(1), want(2), want(3, "Reworded"), want(4), want(9, "Back")], existing: existing,
                               ended: [ref(5), ref(6)])
        #expect(actions == [
            .create(want(1)),
            .update(handle: "h3", want(3, "Reworded")),
            .reopen(handle: "h9", want(9, "Back")),
            complete(existing[3]),
            complete(existing[4]),  // completed by hand first; now it is marked
        ])
    }

    @Test func endedIssueThatComesBackIsReopened() {
        var reminder = have("h1", 1)
        guard case .complete(_, _, _, let notes)? = planSync(desired: [], existing: [reminder], ended: [ref(1)]).first else {
            #expect(Bool(false), "expected a complete action"); return
        }
        reminder.isCompleted = true
        reminder.notes = notes
        #expect(planSync(desired: [], existing: [reminder], ended: [ref(1)]) == [])
        #expect(planSync(desired: [want(1)], existing: [reminder], ended: []) == [.reopen(handle: "h1", want(1))])
    }

    @Test func planIsIdempotent() {
        #expect(planSync(desired: [want(1), want(2)], existing: [have("h1", 1), have("h2", 2)], ended: []) == [])
    }

    @Test func unconfirmedIssuesCompleteNothing() {
        #expect(planSync(desired: [], existing: [have("h1", 1)], ended: []) == [])
    }

    @Test func lookUps() {
        let other = ExistingReminder(handle: "h6", key: "g.example/me/skipped/1", title: "", notes: "", isCompleted: false)
        let ledger = ExistingReminder(handle: "h7", key: "gtok/O-1", title: "", notes: "", isCompleted: false)
        let existing = [have("h1", 1), have("h2", 2), have("h2b", 2), have("h3", 3, done: true),
                        have("h4", 4, done: true, ended: true), have("h5", 5, ended: true), other, ledger]
        for exclude in [["skipped"], ["me/skipped"]] {
            #expect(issuesToLookUp(on: "g.example", waiting: [issue(1)], existing: existing, exclude: exclude) == [ref(2), ref(3), ref(5)])
        }
        #expect(issuesToLookUp(on: "g.example", waiting: [issue(1)], existing: existing, exclude: ["skipped"], owners: ["Me"]) == [ref(2), ref(3), ref(5)])
        #expect(issuesToLookUp(on: "g.example", waiting: [issue(1)], existing: existing, exclude: [], owners: ["them"]) == [])
        #expect(issuesToLookUp(on: "other.example", waiting: [], existing: existing, exclude: []) == [])
        #expect(issuesToLookUp(on: "g.example", waiting: [issue(1)], existing: existing, exclude: ["you/skipped"]).contains(ref(1, repo: "skipped")))
    }

    @Test func ledgerRemindersAreCompletedOnce() {
        let open = ExistingReminder(handle: "h1", key: "gtok/O-1", title: "gtok: A", notes: "n", isCompleted: false)
        let done = ExistingReminder(handle: "h2", key: "gtok/#0123456789abcdef", title: "gtok: B", notes: "", isCompleted: true)
        #expect(planSync(desired: [want(1)], existing: [open, done], ended: []) == [.create(want(1)), complete(open)])
        // Nothing found at all is no reason to clear the list
        #expect(planSync(desired: [], existing: [open, done], ended: []) == [])
    }
}
