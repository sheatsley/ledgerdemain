import Foundation

/// One item from a ledger's `## Waiting on Ryan` section.
public struct LedgerItem: Equatable {
    /// Stable ID such as `O-25`, if the item has one.
    public var id: String?
    /// Title with inline Markdown (backticks, bold, links) removed.
    public var title: String
    /// Indented lines under a checkbox, or a table row's Notes cell.
    public var notes: String
    /// The `### <Kind>` sub-heading the item sits under, if any.
    public var kind: String?
    /// True for a checked box (`- [x]`).
    public var isDone: Bool
    /// 1-based line number in the ledger.
    public var line: Int

    public init(id: String? = nil, title: String, notes: String = "", kind: String? = nil, isDone: Bool = false, line: Int = 0) {
        self.id = id
        self.title = title
        self.notes = notes
        self.kind = kind
        self.isDone = isDone
        self.line = line
    }
}

/// The parsed `## Waiting on Ryan` section of a ledger. See
/// `docs/format.md` for the format.
public struct Ledger: Equatable {
    public static let heading = "## Waiting on Ryan"

    /// False when the ledger has no `## Waiting on Ryan` heading. Such a
    /// ledger is skipped by sync, so its reminders are left alone.
    public var hasSection: Bool
    public var items: [LedgerItem]
    public var warnings: [String]

    public var openItems: [LedgerItem] { items.filter { !$0.isDone } }

    public static func parse(_ text: String) -> Ledger {
        var parser = SectionParser()
        return parser.parse(text)
    }
}

/// True for an ID token such as `O-25`: capital letters, a hyphen, digits.
func isItemID(_ token: Substring) -> Bool {
    guard let dash = token.firstIndex(of: "-") else { return false }
    let letters = token[..<dash]
    let digits = token[token.index(after: dash)...]
    return !letters.isEmpty && !digits.isEmpty
        && letters.allSatisfy { $0.isASCII && $0.isUppercase }
        && digits.allSatisfy { $0.isASCII && $0.isNumber }
}

/// Removes inline Markdown that reads badly in a reminder title: backticks,
/// bold markers, and link targets (`[text](url)` becomes `text`).
func plainText(_ markdown: String) -> String {
    var out = ""
    var rest = Substring(markdown)
    while let open = rest.firstIndex(of: "[") {
        out += rest[..<open]
        let afterOpen = rest[rest.index(after: open)...]
        if let close = afterOpen.firstIndex(of: "]"),
           afterOpen[close...].hasPrefix("]("),
           let end = afterOpen[close...].firstIndex(of: ")") {
            out += afterOpen[..<close]
            rest = afterOpen[afterOpen.index(after: end)...]
        } else {
            out += "["
            rest = afterOpen
        }
    }
    out += rest
    for marker in ["**", "__", "`"] {
        out = out.replacingOccurrences(of: marker, with: "")
    }
    return out.trimmingCharacters(in: .whitespaces)
}

/// A ledger line after HTML comments are removed.
private struct SourceLine {
    var number: Int
    var text: String
    var fenced: Bool
}

private struct SectionParser {
    var items: [LedgerItem] = []
    var warnings: [String] = []
    var kind: String?
    // The checkbox item whose notes are being collected
    var current: LedgerItem?
    var noteLines: [String] = []
    var pendingBlanks = 0
    // Column positions of the table being read, by lowercased header
    var tableColumns: [String: Int]?
    var inTable = false

    mutating func parse(_ text: String) -> Ledger {
        let lines = Self.sourceLines(text)
        let headings = lines.filter { !$0.fenced && Self.isSectionHeading($0.text) }
        guard let start = headings.first else {
            return Ledger(hasSection: false, items: [], warnings: ["no \"\(Ledger.heading)\" heading"])
        }
        if headings.count > 1 {
            let others = headings.dropFirst().map { String($0.number) }.joined(separator: ", ")
            warnings.append("more than one \"\(Ledger.heading)\" heading; using line \(start.number), ignoring line \(others)")
        }
        for line in lines where line.number > start.number {
            if !line.fenced && (line.text.hasPrefix("# ") || line.text.hasPrefix("## ") || line.text == "#" || line.text == "##") {
                break
            }
            consume(line)
        }
        finishItem()
        return Ledger(hasSection: true, items: items, warnings: warnings)
    }

    static func isSectionHeading(_ text: String) -> Bool {
        var t = Substring(text)
        while t.last == " " || t.last == "\t" { t = t.dropLast() }
        return t == Ledger.heading
    }

    /// Splits the text into lines, drops HTML comments (`<!-- ... -->`,
    /// possibly spanning lines) outside code fences, and marks lines inside
    /// code fences. A line that held only a comment is dropped entirely.
    static func sourceLines(_ text: String) -> [SourceLine] {
        var result: [SourceLine] = []
        var inComment = false
        var inFence = false
        var number = 0
        // "\r\n" is one Character in Swift, so normalize before splitting
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            number += 1
            let line = String(raw)
            if !inComment {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                    inFence.toggle()
                    result.append(SourceLine(number: number, text: line, fenced: true))
                    continue
                }
                if inFence {
                    result.append(SourceLine(number: number, text: line, fenced: true))
                    continue
                }
            }
            var kept = ""
            var rest = Substring(line)
            var hadComment = inComment
            while !rest.isEmpty {
                if inComment {
                    guard let end = rest.range(of: "-->") else { rest = ""; break }
                    rest = rest[end.upperBound...]
                    inComment = false
                } else if let open = rest.range(of: "<!--") {
                    kept += rest[..<open.lowerBound]
                    rest = rest[open.upperBound...]
                    inComment = true
                    hadComment = true
                } else {
                    kept += rest
                    rest = ""
                }
            }
            if hadComment && kept.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            result.append(SourceLine(number: number, text: kept, fenced: false))
        }
        return result
    }

    mutating func consume(_ line: SourceLine) {
        let text = line.text
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let indented = text.first == " " || text.first == "\t"

        if trimmed.isEmpty {
            if current != nil { pendingBlanks += 1 }
            inTable = false
            return
        }
        // Indented lines under a checkbox are its notes
        if current != nil && indented {
            noteLines.append(contentsOf: Array(repeating: "", count: pendingBlanks))
            pendingBlanks = 0
            noteLines.append(text)
            return
        }
        finishItem()
        if line.fenced { return }

        if text.hasPrefix("### ") {
            let name = text.dropFirst(4).trimmingCharacters(in: .whitespaces)
            kind = name.isEmpty ? nil : name
            inTable = false
            return
        }
        if trimmed.hasPrefix("|") {
            tableRow(trimmed, line: line.number)
            return
        }
        inTable = false
        if let (mark, rest) = Self.checkbox(text) {
            startCheckbox(mark: mark, rest: rest, line: line.number)
            return
        }
        if !indented, let first = text.first, "-*+".contains(first), text.dropFirst().first == " " {
            warnings.append("line \(line.number): list item without a checkbox is not synced")
        }
        // Anything else (such as "None.") is plain text and ignored
    }

    /// Matches `- [ ] rest` at the start of a line (`*` and `+` bullets too).
    static func checkbox(_ text: String) -> (Character, Substring)? {
        let chars = Array(text.prefix(6))
        guard chars.count >= 5, "-*+".contains(chars[0]), chars[1] == " ",
              chars[2] == "[", chars[4] == "]" else { return nil }
        if chars.count == 6 && chars[5] != " " { return nil }
        return (chars[3], text.dropFirst(5))
    }

    mutating func startCheckbox(mark: Character, rest: Substring, line: Int) {
        let isDone: Bool
        switch mark {
        case " ": isDone = false
        case "x", "X": isDone = true
        default:
            warnings.append("line \(line): unknown checkbox mark [\(mark)]; not synced")
            return
        }
        var body = rest.trimmingCharacters(in: .whitespaces)[...]
        var id: String?
        if let space = body.firstIndex(of: " "), isItemID(body[..<space]) {
            id = String(body[..<space])
            body = body[space...].drop(while: { $0 == " " })
        } else if isItemID(body) {
            // A bare ID is its own title
            id = String(body)
        }
        let title = plainText(String(body))
        if title.isEmpty {
            warnings.append("line \(line): checkbox without a title; not synced")
            return
        }
        current = LedgerItem(id: id, title: title, kind: kind, isDone: isDone, line: line)
    }

    mutating func finishItem() {
        guard var item = current else { return }
        item.notes = Self.dedent(noteLines)
        add(item)
        current = nil
        noteLines = []
        pendingBlanks = 0
    }

    /// Removes the indentation all note lines share.
    static func dedent(_ lines: [String]) -> String {
        let indents = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { $0.prefix(while: { $0 == " " || $0 == "\t" }).count }
        let strip = indents.min() ?? 0
        return lines.map { line in
            let trimmedEnd = line.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            return trimmedEnd.count >= strip ? String(trimmedEnd.dropFirst(strip)) : ""
        }.joined(separator: "\n")
    }

    /// Splits a table row on `|`, honouring `\|` escapes.
    static func cells(_ row: String) -> [String] {
        var cells: [String] = []
        var cell = ""
        var escaped = false
        for ch in row {
            if escaped {
                cell.append(ch == "|" ? "|" : "\\")
                if ch != "|" { cell.append(ch) }
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "|" {
                cells.append(cell)
                cell = ""
            } else {
                cell.append(ch)
            }
        }
        if escaped { cell.append("\\") }
        cells.append(cell)
        // A row starts (and usually ends) with a pipe
        if cells.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeFirst() }
        if cells.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { cells.removeLast() }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    mutating func tableRow(_ row: String, line: Int) {
        let cells = Self.cells(row)
        let isSeparator = !cells.isEmpty && cells.allSatisfy { cell in
            !cell.isEmpty && cell.allSatisfy { $0 == "-" || $0 == ":" }
        }
        if isSeparator { return }
        if !inTable {
            // First row of a new table: the header, if it names an Item column
            inTable = true
            let names = cells.map { $0.lowercased() }
            if let item = names.firstIndex(of: "item") {
                var columns = ["item": item]
                columns["#"] = names.firstIndex(of: "#") ?? names.firstIndex(of: "id")
                columns["notes"] = names.firstIndex(of: "notes")
                tableColumns = columns
                return
            }
            warnings.append("line \(line): table without an \"Item\" header; reading columns as # | Item | Notes")
            tableColumns = ["#": 0, "item": 1, "notes": 2]
        }
        let columns = tableColumns ?? ["#": 0, "item": 1, "notes": 2]
        func cell(_ name: String) -> String {
            guard let i = columns[name], i < cells.count else { return "" }
            return cells[i]
        }
        let title = plainText(cell("item"))
        if title.isEmpty {
            warnings.append("line \(line): table row without an item; not synced")
            return
        }
        let idCell = plainText(cell("#"))
        let id = isItemID(Substring(idCell)) ? idCell : nil
        let notes = cell("notes")
            .replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<br />", with: "\n")
        add(LedgerItem(id: id, title: title, notes: notes, kind: kind, isDone: false, line: line))
    }

    mutating func add(_ item: LedgerItem) {
        if let id = item.id, let other = items.first(where: { $0.id == id }) {
            warnings.append("line \(item.line): ID \(id) already used on line \(other.line); not synced")
            return
        }
        items.append(item)
    }
}
