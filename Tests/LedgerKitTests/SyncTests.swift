import Foundation
import Testing
@testable import LedgerKit

struct SyncTests {

    @Test func keys() {
        #expect(itemKey(project: "gtok", item: LedgerItem(id: "O-25", title: "x")) == "gtok/O-25")
        let hashed = itemKey(project: "gtok", item: LedgerItem(title: "Pick a logo"))
        #expect(hashed.hasPrefix("gtok/#"))
        #expect(hashed.count == "gtok/#".count + 16)
        // Stable across runs and platforms
        #expect(fnv1a64("") == "cbf29ce484222325")
        #expect(fnv1a64("a") == "af63dc4c8601ec8c")
        #expect(project(ofKey: hashed) == "gtok")
    }

    @Test func notesCarryKindAsHashtag() {
        #expect(reminderNotes(for: LedgerItem(title: "t", notes: "n", kind: "Check")) == "n\n\n#Check")
        #expect(reminderNotes(for: LedgerItem(title: "t", kind: "Needs Merge")) == "#NeedsMerge")
        #expect(reminderNotes(for: LedgerItem(title: "t", notes: "n")) == "n")
    }

    @Test func desiredSkipsDoneAndDuplicates() {
        let ledger = Ledger.parse("## Waiting on Ryan\n- [x] Done\n- [ ] Same\n- [ ] Same\n- [ ] O-1 Other\n")
        let (reminders, warnings) = desiredReminders(for: ledger, project: "gtok", list: "ledgerdemain")
        #expect(reminders.map(\.title) == ["gtok: Same", "gtok: Other"])
        #expect(reminders[1].key == "gtok/O-1")
        #expect(reminders[1].list == "ledgerdemain")
        #expect(warnings.count == 1)
    }

    func want(_ key: String, _ title: String, notes: String = "") -> DesiredReminder {
        DesiredReminder(key: key, list: "gtok", title: title, notes: notes)
    }

    func have(_ handle: String, _ key: String, _ title: String, notes: String = "", done: Bool = false) -> ExistingReminder {
        ExistingReminder(handle: handle, key: key, title: title, notes: notes, isCompleted: done)
    }

    @Test func plan() {
        let desired = [
            want("gtok/O-1", "New"),
            want("gtok/O-2", "Same"),
            want("gtok/O-3", "Reworded", notes: "n"),
            want("gtok/O-4", "Completed in Reminders"),
        ]
        let existing = [
            have("h2", "gtok/O-2", "Same"),
            have("h3", "gtok/O-3", "Original"),
            have("h4", "gtok/O-4", "Completed in Reminders", done: true),
            have("h5", "gtok/O-5", "Left the ledger"),
            have("h6", "gtok/O-6", "Left and already done", done: true),
            have("h7", "other/O-1", "Project not synced this run"),
        ]
        let actions = planSync(desired: desired, existing: existing, syncedProjects: ["gtok"])
        #expect(actions == [
            .create(want("gtok/O-1", "New")),
            .update(handle: "h3", want("gtok/O-3", "Reworded", notes: "n")),
            .complete(handle: "h5", key: "gtok/O-5", title: "Left the ledger"),
        ])
    }

    @Test func planIsIdempotent() {
        let desired = [want("gtok/O-1", "A", notes: "x"), want("gtok/#0123456789abcdef", "B")]
        let existing = desired.enumerated().map { i, d in have("h\(i)", d.key, d.title, notes: d.notes) }
        #expect(planSync(desired: desired, existing: existing, syncedProjects: ["gtok"]) == [])
    }

    @Test func skippedLedgerCompletesNothing() {
        let existing = [have("h1", "gtok/O-1", "A")]
        #expect(planSync(desired: [], existing: existing, syncedProjects: []) == [])
        #expect(planSync(desired: [], existing: existing, syncedProjects: ["gtok"]) == [.complete(handle: "h1", key: "gtok/O-1", title: "A")])
    }

    @Test func scanAndLoad() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        let other = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? fm.removeItem(atPath: root); try? fm.removeItem(atPath: other) }
        func write(_ path: String, _ text: String) throws {
            try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try text.write(toFile: path, atomically: true, encoding: .utf8)
        }
        try write(root + "/good/ledger.md", "## Waiting on Ryan\n- [ ] O-1 A\n")
        try write(root + "/headless/ledger.md", "# Ledger\n")
        try write(root + "/skipme/ledger.md", "## Waiting on Ryan\n- [ ] B\n")
        try write(root + "/.hidden/ledger.md", "## Waiting on Ryan\n- [ ] C\n")
        try write(root + "/noledger/README.md", "hi\n")
        try write(root + "/deep/sub/ledger.md", "## Waiting on Ryan\n- [ ] D\n")
        try write(root + "/ledger.md", "## Waiting on Ryan\n- [ ] E\n")
        try write(other + "/good/ledger.md", "## Waiting on Ryan\n- [ ] F\n")

        let config = Config(roots: [root, other, root + "/missing"], exclude: ["skipme"])
        let scan = scanLedgers(config)
        #expect(scan.sources == [
            LedgerSource(path: root + "/good/ledger.md", name: "good"),
            LedgerSource(path: root + "/headless/ledger.md", name: "headless"),
        ])
        #expect(scan.warnings.count == 2, "\(scan.warnings)")  // same name in other, missing root

        let good = loadLedger(scan.sources[0], list: "L")
        #expect(good.isSynced)
        #expect(good.reminders == [DesiredReminder(key: "good/O-1", list: "L", title: "good: A", notes: "")])
        #expect(!(loadLedger(scan.sources[1], list: "L").isSynced))

        let missing = loadLedger(LedgerSource(path: root + "/nope/ledger.md", name: "nope"), list: "L")
        #expect(!(missing.isSynced))
        #expect(missing.ledger == nil)
        #expect(missing.warnings.count == 1)
    }

    @Test func syncRecordRoundTrip() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path + "/state/last-sync.json"
        defer { try? FileManager.default.removeItem(atPath: (path as NSString).deletingLastPathComponent) }
        #expect(SyncRecord.load(path: path) == nil)
        let record = SyncRecord(date: Date(timeIntervalSince1970: 1_800_000_000), error: nil, changes: 3, ledgers: 7)
        try record.save(path: path)
        #expect(SyncRecord.load(path: path) == record)
    }
}
