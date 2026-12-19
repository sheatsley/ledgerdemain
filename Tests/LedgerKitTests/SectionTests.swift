import Foundation
import Testing
@testable import LedgerKit

struct SectionTests {
    let issue = RemoteIssue(ref: IssueRef(server: "g.example", owner: "me", repo: "gtok", number: 3), title: "Pick a logo",
                            url: "https://g.example/me/gtok/issues/3", labels: ["waiting-on-me", "decide"])
    var want: DesiredReminder { DesiredReminder(issue, label: "waiting-on-me", list: "L") }

    @Test func sectionIsTheRepo() {
        #expect(want.section == "gtok")
        #expect(want.title == "gtok: Pick a logo")
        #expect(want.sectionTitle == "Pick a logo")
        #expect(want.link == "https://g.example/me/gtok/issues/3")
    }

    @Test func helperInput() throws {
        let data = try #require(want.helperInput())
        let input = try JSONDecoder().decode([String: String].self, from: data)
        #expect(input == [
            "list": "L", "section": "gtok", "title": "Pick a logo", "url": "https://g.example/me/gtok/issues/3",
            "notes": "https://g.example/me/gtok/issues/3\n\n#decide\n\nledgerdemain://item/g.example/me/gtok/3",
        ])
        #expect(DesiredReminder(key: "k/o/r/1", list: "L", title: "t", notes: "").helperInput() == nil)
    }

    @Test func helperKey() throws {
        let data = try #require(want.helperInput())
        let notes = try #require(try JSONDecoder().decode([String: String].self, from: data)["notes"])
        #expect(ReminderAddress.helperKey(notes: notes) == want.key)
        #expect(ReminderAddress.notesWithoutAddress(notes) == want.notes)
        #expect(ReminderAddress.helperKey(notes: "see ledgerdemain://item/g.example/me/gtok/3 for more") == nil)
        #expect(ReminderAddress.helperKey(notes: "ledgerdemain://item/") == nil)
        #expect(ReminderAddress.helperKey(notes: "https://g.example") == nil)
        let spaced = try #require(ReminderAddress.string(forKey: "g.example/me/a b/1"))
        #expect(spaced == "ledgerdemain://item/g.example/me/a%20b/1")
        #expect(ReminderAddress.helperKey(notes: "x\n" + spaced) == "g.example/me/a b/1")
    }

    @Test func titleKeepsItsForm() {
        // Made outside a section: keeps the prefix
        #expect(want.titled(like: "gtok: Old title").title == "gtok: Pick a logo")
        // Made by the helper, in the section: no prefix
        #expect(want.titled(like: "Old title").title == "Pick a logo")
        #expect(want.titled(like: "Pick a logo").title == "Pick a logo")
        #expect(want.titled(like: "gtok: Pick a logo").title == "gtok: Pick a logo")
    }

    @Test func helperRemindersAreClaimedNotRecreated() {
        let made = ExistingReminder(handle: "h1", key: want.key, title: "Pick a logo", notes: want.notes, isCompleted: false, isClaimed: false)
        #expect(planSync(desired: [want], existing: [made], ended: []) == [.claim(handle: "h1", key: want.key, notes: want.notes)])
        var renamed = want
        renamed.sectionTitle = "Pick the logo"
        renamed.title = "gtok: Pick the logo"
        var expected = renamed
        expected.title = "Pick the logo"
        #expect(planSync(desired: [renamed], existing: [made], ended: []) == [
            .claim(handle: "h1", key: want.key, notes: want.notes), .update(handle: "h1", expected),
        ])
    }

    @Test func reopenKeepsTheTitleForm() {
        let ended = ExistingReminder(handle: "h1", key: want.key, title: "Pick a logo",
                                     notes: want.notes + "\n\n" + ExistingReminder.endedMark, isCompleted: true)
        var expected = want
        expected.title = "Pick a logo"
        #expect(planSync(desired: [want], existing: [ended], ended: []) == [.reopen(handle: "h1", expected)])
    }
}

struct ShortcutsTests {
    /// A stand-in for `shortcuts`: a shell script.
    func fake(_ script: String) throws -> String {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("fake-shortcuts-\(UUID().uuidString)").path
        try ("#!/bin/sh\n" + script).write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return path
    }

    @Test func findsTheHelper() throws {
        let listed = Shortcuts(executable: try fake("printf 'Other\\n\(Shortcuts.helperName)\\n'"))
        #expect(try listed.hasHelper())
        let without = Shortcuts(executable: try fake("echo 'Ledgerdemain Helper v0'"))
        #expect(try !without.hasHelper())
    }

    @Test func passesTheInputAsAFile() throws {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("copy-\(UUID().uuidString)").path
        // Arguments: run <name> --input-path <file>. Standard input is empty.
        let shortcuts = Shortcuts(executable: try fake("""
            [ "$1" = run ] && [ "$2" = "\(Shortcuts.helperName)" ] && [ "$3" = --input-path ] || exit 3
            [ -z "$(cat)" ] || exit 4
            cp "$4" '\(copy)'
            echo "$4" >> '\(copy).path'
            """))
        try shortcuts.run(Shortcuts.helperName, input: Data("{\"a\":1}".utf8))
        #expect(FileManager.default.contents(atPath: copy) == Data("{\"a\":1}".utf8))
        let path = try String(contentsOfFile: copy + ".path", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(!FileManager.default.fileExists(atPath: path), "the input file is removed")
    }

    @Test func failures() throws {
        #expect(throws: Shortcuts.Failure.failed(status: 1, message: "no such shortcut")) {
            try Shortcuts(executable: try fake("echo 'no such shortcut' >&2; exit 1")).run("x", input: Data())
        }
        #expect(throws: Shortcuts.Failure.timedOut(seconds: 1)) {
            try Shortcuts(executable: try fake("exec sleep 10"), timeout: 1).run("x", input: Data())
        }
        #expect(throws: (any Error).self) {
            try Shortcuts(executable: "/nonexistent/shortcuts").names()
        }
    }
}
