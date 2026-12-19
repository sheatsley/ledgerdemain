import Foundation
import Testing
@testable import LedgerKit

struct SectionTests {
    func issue(_ number: Int, _ title: String = "Pick a logo") -> RemoteIssue {
        RemoteIssue(ref: IssueRef(server: "g.example", owner: "me", repo: "gtok", number: number), title: title,
                    url: "https://g.example/me/gtok/issues/\(number)", labels: ["waiting-on-me"])
    }

    func want(_ number: Int, _ title: String = "Pick a logo") -> DesiredReminder {
        DesiredReminder(issue(number, title), label: "waiting-on-me", list: "L")
    }

    func have(_ handle: String, _ number: Int, _ title: String, done: Bool = false) -> ExistingReminder {
        ExistingReminder(handle: handle, key: want(number).key, title: title, notes: want(number).notes, isCompleted: done)
    }

    @Test func sectionIsTheRepo() {
        #expect(want(3).section == "gtok")
        #expect(want(3).title == "gtok: Pick a logo")
        #expect(want(3).sectionTitle == "Pick a logo")
    }

    @Test func titleKeepsItsForm() {
        #expect(want(3).titled(like: "gtok: Old title").title == "gtok: Pick a logo")
        #expect(want(3).titled(like: "Old title").title == "Pick a logo")
        #expect(want(3).titled(like: "Pick a logo").title == "Pick a logo")
        #expect(want(3).titled(like: "gtok: Pick a logo").title == "gtok: Pick a logo")
    }

    @Test func reopenKeepsTheTitleForm() {
        let ended = ExistingReminder(handle: "h1", key: want(3).key, title: "Pick a logo",
                                     notes: want(3).notes + "\n\n" + ExistingReminder.endedMark, isCompleted: true)
        var expected = want(3)
        expected.title = "Pick a logo"
        #expect(planSync(desired: [want(3)], existing: [ended], ended: []) == [.reopen(handle: "h1", expected)])
    }

    @Test func checksEveryOpenReminder() {
        let existing = [
            have("new", 1, "gtok: Pick a logo"),
            have("old", 2, "gtok: Pick a logo"),
            have("placed", 3, "Pick a logo"),
            have("done", 4, "gtok: Pick a logo", done: true),
            have("gone", 5, "gtok: Pick a logo"),
            have("prefixedIssue", 6, "gtok: v2"),  // the issue's own title starts with "gtok: "
        ]
        let placements = sectionPlacements(desired: [want(1), want(2), want(3), want(4), want(6, "gtok: v2")],
                                           existing: existing, created: [want(1).key])
        #expect(placements == [
            SectionPlacement(handle: "new", key: want(1).key, section: "gtok", title: "Pick a logo", needsTitle: true, isNew: true),
            SectionPlacement(handle: "old", key: want(2).key, section: "gtok", title: "Pick a logo", needsTitle: true, isNew: false),
            SectionPlacement(handle: "placed", key: want(3).key, section: "gtok", title: "Pick a logo", needsTitle: false, isNew: false),
            SectionPlacement(handle: "prefixedIssue", key: want(6).key, section: "gtok", title: "gtok: v2", needsTitle: false, isNew: false),
        ])
    }

    final class FakeSections: SectionStore {
        var sections: [String: String] = [:]
        var failOn: Set<String> = []
        var readFails = false
        var reads: [String] = []
        var moves: [String] = []

        func sectionName(ofReminder handle: String) throws -> String {
            reads.append(handle)
            if readFails { throw CocoaError(.featureUnsupported) }
            return sections[handle] ?? ""
        }

        func place(reminder handle: String, inSection name: String) throws {
            if failOn.contains(handle) { throw CocoaError(.featureUnsupported) }
            moves.append(handle)
            sections[handle] = name
        }
    }

    func placement(_ handle: String, new: Bool = false, placed: Bool = false) -> SectionPlacement {
        SectionPlacement(handle: handle, key: "k/" + handle, section: "gtok", title: "T " + handle,
                         needsTitle: !placed, isNew: new)
    }

    @Test func placing() {
        let store = FakeSections()
        store.sections = ["inOther": "other", "there": "gtok", "dragged": "other", "takenOut": "", "prefixedThere": "gtok"]
        let outcome = placeInSections([
            placement("new", new: true),
            placement("old"),
            placement("inOther"),
            placement("prefixedThere"),
            placement("there", placed: true),
            placement("dragged", placed: true),
            placement("takenOut", placed: true),
        ], store: store)
        #expect(!store.reads.contains("new"), "a new reminder isn't read first")
        #expect(store.moves == ["new", "old", "inOther", "dragged", "takenOut"], "one already in its section isn't moved")
        #expect(Set(store.sections.values) == ["gtok"])
        #expect(outcome.retitled == ["new": "T new", "old": "T old", "inOther": "T inOther", "prefixedThere": "T prefixedThere"])
        #expect(outcome.placed == ["k/new", "k/old", "k/inOther"])
        #expect(outcome.movedBack == ["k/dragged", "k/takenOut"])
        #expect(outcome.changes == 6)
        #expect(outcome.failure == nil)
    }

    @Test func aSecondSyncChangesNothing() {
        let store = FakeSections()
        _ = placeInSections([placement("a", new: true), placement("b")], store: store)
        let again = placeInSections([placement("a", placed: true), placement("b", placed: true)], store: store)
        #expect(store.moves == ["a", "b"])
        #expect(again == SectionOutcome())
    }

    @Test func dryRunOnlyReads() {
        let store = FakeSections()
        store.sections = ["dragged": "other", "there": "gtok"]
        let outcome = placeInSections([placement("old"), placement("dragged", placed: true), placement("there", placed: true)],
                                      store: store, apply: false)
        #expect(store.moves.isEmpty)
        #expect(store.sections == ["dragged": "other", "there": "gtok"])
        #expect(outcome.placed == ["k/old"])
        #expect(outcome.movedBack == ["k/dragged"])
    }

    @Test func firstFailureStopsTheRest() {
        let store = FakeSections()
        store.failOn = ["b"]
        let outcome = placeInSections([placement("a", new: true), placement("b", new: true), placement("c", new: true)], store: store)
        #expect(outcome.retitled == ["a": "T a"])
        #expect(store.sections["c"] == nil)
        #expect(outcome.failure?.hasPrefix("k/b: ") == true)
    }

    @Test func aFailedCheckLeavesTheReminder() {
        let store = FakeSections()
        store.readFails = true
        let outcome = placeInSections([placement("old"), placement("dragged", placed: true)], store: store)
        #expect(outcome.retitled.isEmpty)
        #expect(outcome.movedBack.isEmpty)
        #expect(store.moves.isEmpty)
        #expect(outcome.failure != nil)
    }
}

struct SectionOrderTests {
    final class FakeOrder: SectionOrderStore {
        var lists: [String: [ListSection]] = [:]
        var saves = 0
        var fails = false

        func sections(inList name: String) throws -> [ListSection] { lists[name] ?? [] }

        func orderSections(inList name: String, ids: [String]) throws {
            if fails { throw CocoaError(.featureUnsupported) }
            saves += 1
            let byID = Dictionary(uniqueKeysWithValues: (lists[name] ?? []).map { ($0.id, $0) })
            lists[name] = ids.compactMap { byID[$0] }
        }
    }

    func sections(_ names: String...) -> [ListSection] {
        names.enumerated().map { ListSection(id: "id\($0.offset)", name: $0.element) }
    }

    @Test func sortsLikeTheFinder() {
        let names = sortedSections(sections("homelab", "Bad_advice", "gtok", "app10", "app9", "dnd_companion")).map(\.name)
        #expect(names == ["app9", "app10", "Bad_advice", "dnd_companion", "gtok", "homelab"])
    }

    @Test func sameNamesKeepTheirOrder() {
        #expect(sortedSections(sections("b", "a", "b")).map(\.id) == ["id1", "id0", "id2"])
    }

    @Test func sortsOnlyWhenNeeded() {
        let store = FakeOrder()
        store.lists["L"] = sections("switchboard", "homelab", "gtok")
        #expect(sortSections(inList: "L", store: store) == SectionSort(sorted: ["gtok", "homelab", "switchboard"]))
        #expect(store.lists["L"]?.map(\.name) == ["gtok", "homelab", "switchboard"])
        #expect(sortSections(inList: "L", store: store) == SectionSort())
        #expect(store.saves == 1, "a sorted list isn't saved again")
        #expect(sortSections(inList: "missing", store: store) == SectionSort())
    }

    @Test func dryRunOnlyReads() {
        let store = FakeOrder()
        store.lists["L"] = sections("b", "a")
        #expect(sortSections(inList: "L", store: store, apply: false) == SectionSort(sorted: ["a", "b"]))
        #expect(store.saves == 0)
        #expect(store.lists["L"]?.map(\.name) == ["b", "a"])
    }

    @Test func aFailureLeavesTheOrder() {
        let store = FakeOrder()
        store.lists["L"] = sections("b", "a")
        store.fails = true
        let result = sortSections(inList: "L", store: store)
        #expect(result.sorted == nil)
        #expect(result.failure != nil)
        #expect(store.lists["L"]?.map(\.name) == ["b", "a"])
    }
}
