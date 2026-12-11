import Foundation
import Testing
@testable import LedgerKit

struct SummaryTests {

    func loaded(_ name: String, _ text: String) -> LoadedLedger {
        let ledger = Ledger.parse(text)
        let (reminders, warnings) = desiredReminders(for: ledger, project: name, list: "ledgerdemain")
        return LoadedLedger(source: LedgerSource(path: "/r/\(name)/ledger.md", name: name),
                            ledger: ledger, reminders: reminders, warnings: ledger.warnings + warnings)
    }

    @Test func countsSyncedItemsAndSkippedLedgers() {
        let summary = Summary([
            loaded("a", "## Waiting on Ryan\n- [ ] One\n- [ ] Two\n- [x] Done\n"),
            loaded("b", "## Waiting on Ryan\n- [ ] Three\n"),
            loaded("c", "## Waiting on Ryan\n\nNone.\n"),
            loaded("d", "# Ledger\n"),
        ])
        #expect(summary.openItems == 3)
        #expect(summary.reposWaiting == 2)
        #expect(summary.skipped == 1)
        #expect(summary.warnings == 1)
        #expect(summary.headline == "3 items waiting in 2 repos")
    }

    @Test func headlineSingularAndEmpty() {
        #expect(Summary([]).headline == "Nothing waiting on you")
        #expect(Summary([loaded("a", "## Waiting on Ryan\n- [ ] One\n")]).headline == "1 item waiting in 1 repo")
    }
}
