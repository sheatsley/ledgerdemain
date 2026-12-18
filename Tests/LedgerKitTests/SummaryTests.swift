import Foundation
import Testing
@testable import LedgerKit

struct SummaryTests {
    func issue(_ owner: String, _ repo: String, _ number: Int) -> RemoteIssue {
        RemoteIssue(ref: IssueRef(server: "g.example", owner: owner, repo: repo, number: number), title: "t", url: "u", labels: ["waiting-on-me"])
    }

    @Test func counts() {
        let summary = Summary([issue("me", "a", 1), issue("me", "a", 2), issue("you", "a", 1)])
        #expect(summary.issues == 3)
        #expect(summary.repos == 2)
        #expect(summary.headline == "3 issues waiting in 2 repos")
        #expect(Summary([issue("me", "a", 1)]).headline == "1 issue waiting in 1 repo")
        #expect(Summary([]).headline == "Nothing waiting on you")
    }

    @Test func syncRecordRoundTrip() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path + "/state/last-sync.json"
        defer { try? FileManager.default.removeItem(atPath: ((path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent) }
        #expect(SyncRecord.load(path: path) == nil)
        let record = SyncRecord(date: Date(timeIntervalSince1970: 1_800_000_000), changes: 3, summary: Summary([issue("me", "a", 1)]))
        try record.save(path: path)
        #expect(SyncRecord.load(path: path) == record)
        #expect(record.outcome == "1 issue waiting in 1 repo")
    }

    @Test func readsRecordFromVersion02() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: path) }
        try #"{"changes": 2, "date": "2026-12-17T18:00:00Z", "ledgers": 9}"#.write(toFile: path, atomically: true, encoding: .utf8)
        #expect(SyncRecord.load(path: path)?.changes == 2)
        #expect(SyncRecord.load(path: path)?.summary == nil)
    }
}
