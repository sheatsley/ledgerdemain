import XCTest
@testable import LedgerKit

final class LedgerTests: XCTestCase {
    // The example from the format spec, inside a fuller ledger
    let specExample = """
    # Ledger

    Open work and decisions.

    ## Waiting on Ryan

    ### Check
    - [ ] O-25 Spot-check the import counts against the source files
      Three sample files are in the shared folder.

    ### Decide
    | # | Item | Notes |
    |---|---|---|
    | O-6 | `.gitignore` additions | Add `.DS_Store` and `__pycache__/` |
    - [ ] Logo or plain word in the README header

    ## Open TODOs

    - [ ] O-7 Not waiting on Ryan

    ## Decisions

    - Ryan decided something.
    """

    func testSpecExample() {
        let ledger = Ledger.parse(specExample)
        XCTAssertTrue(ledger.hasSection)
        XCTAssertEqual(ledger.warnings, [])
        XCTAssertEqual(ledger.items, [
            LedgerItem(id: "O-25", title: "Spot-check the import counts against the source files",
                       notes: "Three sample files are in the shared folder.", kind: "Check", line: 8),
            LedgerItem(id: "O-6", title: ".gitignore additions",
                       notes: "Add `.DS_Store` and `__pycache__/`", kind: "Decide", line: 14),
            LedgerItem(title: "Logo or plain word in the README header", kind: "Decide", line: 15),
        ])
    }

    func testMissingSection() {
        let ledger = Ledger.parse("# Ledger\n\n## Open\n\n- [ ] something\n")
        XCTAssertFalse(ledger.hasSection)
        XCTAssertEqual(ledger.items, [])
        XCTAssertEqual(ledger.warnings.count, 1)
    }

    func testNoneIsEmptyButPresent() {
        let ledger = Ledger.parse("## Waiting on Ryan\n\nNone.\n\n## Done\n")
        XCTAssertTrue(ledger.hasSection)
        XCTAssertEqual(ledger.items, [])
        XCTAssertEqual(ledger.warnings, [])
    }

    func testCheckedItemsAreDone() {
        let ledger = Ledger.parse("## Waiting on Ryan\n- [x] O-1 Done thing\n- [X] Also done\n- [ ] Open thing\n")
        XCTAssertEqual(ledger.items.map(\.isDone), [true, true, false])
        XCTAssertEqual(ledger.openItems.map(\.title), ["Open thing"])
    }

    func testNotesKeepRelativeIndentAndInnerBlankLines() {
        let text = """
        ## Waiting on Ryan
        - [ ] Housekeeping
          - [ ] Archive the old repo.
            Then delete it.

          - [ ] Rerun the scan.

        Trailing paragraph.
        """
        let ledger = Ledger.parse(text)
        XCTAssertEqual(ledger.items.count, 1)
        XCTAssertEqual(ledger.items[0].notes, "- [ ] Archive the old repo.\n  Then delete it.\n\n- [ ] Rerun the scan.")
    }

    func testCommentsAndFencesAreIgnored() {
        let text = """
        ```markdown
        ## Waiting on Ryan
        - [ ] Inside a fence before the section
        ```

        ## Waiting on Ryan

        <!-- Everything that needs Ryan.
        - [ ] Inside a comment -->
        - [ ] Real item <!-- inline comment -->
          <!-- a note-only comment -->
          Real note.

        ```
        ## Not a heading
        - [ ] Inside a fence in the section
        ```
        - [ ] Second item

        ## Next
        """
        let ledger = Ledger.parse(text)
        XCTAssertEqual(ledger.warnings, [])
        XCTAssertEqual(ledger.items.map(\.title), ["Real item", "Second item"])
        XCTAssertEqual(ledger.items[0].notes, "Real note.")
    }

    func testSectionEndsAtNextHeading() {
        let text = "## Waiting on Ryan\n- [ ] A\n# Top\n- [ ] B\n"
        XCTAssertEqual(Ledger.parse(text).items.map(\.title), ["A"])
    }

    func testTemplateWithPlaceholdersAndComments() {
        // The repo-ledger template's section, as a new repo starts with it
        let text = """
        ## Waiting on Ryan

        <!-- Everything that needs Ryan, and nothing else. Keep exactly one "## Waiting on Ryan" heading: the Reminders
        sync reads only this section and warns about a ledger without it. -->

        ### Check
        - [ ] O-1 Look at it
          Indented lines become the reminder's notes.

        ## Open TODOs
        """
        let ledger = Ledger.parse(text)
        XCTAssertEqual(ledger.warnings, [])
        XCTAssertEqual(ledger.items, [
            LedgerItem(id: "O-1", title: "Look at it", notes: "Indented lines become the reminder's notes.", kind: "Check", line: 7),
        ])
    }

    func testIDs() {
        let text = """
        ## Waiting on Ryan
        - [ ] O-25
        - [ ] o-25 lowercase is not an ID
        - [ ] OX-12345 Long ID
        - [ ] O-2b not an ID
        | # | Item | Notes |
        |---|---|---|
        | 1 | Numbered row | |
        """
        let ledger = Ledger.parse(text)
        XCTAssertEqual(ledger.items.map(\.id), ["O-25", nil, "OX-12345", nil, nil])
        XCTAssertEqual(ledger.items.map(\.title), ["O-25", "o-25 lowercase is not an ID", "Long ID", "O-2b not an ID", "Numbered row"])
    }

    func testTitleMarkdownIsRemoved() {
        let ledger = Ledger.parse("## Waiting on Ryan\n- [ ] Merge **PR 12** with `prmerge` per [the docs](https://example.com) [sic]\n")
        XCTAssertEqual(ledger.items[0].title, "Merge PR 12 with prmerge per the docs [sic]")
    }

    func testTableColumnsByHeaderAndEscapes() {
        let text = """
        ## Waiting on Ryan
        | Notes | Item | # |
        |:--|:-:|--:|
        | a \\| b<br>c | Pick one | D-3 |
        """
        let ledger = Ledger.parse(text)
        XCTAssertEqual(ledger.items, [LedgerItem(id: "D-3", title: "Pick one", notes: "a | b\nc", line: 4)])
    }

    func testHeaderlessTableWarns() {
        let ledger = Ledger.parse("## Waiting on Ryan\n| O-1 | Thing | Note |\n")
        XCTAssertEqual(ledger.items, [LedgerItem(id: "O-1", title: "Thing", notes: "Note", line: 2)])
        XCTAssertEqual(ledger.warnings.count, 1)
    }

    func testWarnings() {
        let text = """
        ## Waiting on Ryan
        - Plain bullet
        - [~] Odd mark
        - [ ]
        - [ ] O-1 First
        - [ ] O-1 Duplicate
        ## Waiting on Ryan
        """
        let ledger = Ledger.parse(text)
        XCTAssertEqual(ledger.items.map(\.title), ["First"])
        XCTAssertEqual(ledger.warnings.count, 5, "\(ledger.warnings)")
    }

    func testCRLF() {
        let ledger = Ledger.parse("## Waiting on Ryan\r\n- [ ] A\r\n  note\r\n")
        XCTAssertEqual(ledger.items, [LedgerItem(title: "A", notes: "note", line: 2)])
    }
}
