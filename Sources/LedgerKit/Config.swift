import Foundation

/// One ledger found by scanning: `<root>/<repo>/ledger.md`.
public struct LedgerSource: Equatable {
    /// Absolute path to the ledger file.
    public var path: String
    /// The repo folder's name. Part of each reminder's identity and title.
    public var name: String

    public init(path: String, name: String) {
        self.path = path
        self.name = name
    }
}

/// Settings from the optional config file. Every key has a default, so
/// ledgerdemain works with no config file at all.
public struct Config: Equatable {
    /// Folders whose subfolders are scanned for `ledger.md`.
    public var roots: [String]
    /// Repo folder names to skip.
    public var exclude: [String]
    /// The Reminders list every reminder goes to.
    public var list: String

    public static let defaultList = "ledgerdemain"

    public init(roots: [String], exclude: [String] = [], list: String = Config.defaultList) {
        self.roots = roots
        self.exclude = exclude
        self.list = list
    }

    public static func defaults(home: String = NSHomeDirectory()) -> Config {
        Config(roots: [home + "/repos"])
    }

    public struct Error: Swift.Error, CustomStringConvertible {
        public var description: String
        init(_ line: Int, _ message: String) { description = "line \(line): \(message)" }
        init(_ message: String) { description = message }
    }

    /// The config file path: `$LEDGERDEMAIN_CONFIG`, else
    /// `$XDG_CONFIG_HOME/ledgerdemain/config.toml`, else
    /// `~/.config/ledgerdemain/config.toml`.
    public static func defaultPath(environment: [String: String] = ProcessInfo.processInfo.environment,
                                   home: String = NSHomeDirectory()) -> String {
        if let path = environment["LEDGERDEMAIN_CONFIG"], !path.isEmpty { return path }
        let base = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? home + "/.config"
        return base + "/ledgerdemain/config.toml"
    }

    /// Loads the config file, or the defaults when `path` doesn't exist and
    /// `required` is false.
    public static func load(path: String, required: Bool = false, home: String = NSHomeDirectory()) throws -> Config {
        guard FileManager.default.fileExists(atPath: path) else {
            if required { throw Error("no config file at \(path)") }
            return defaults(home: home)
        }
        let text: String
        do {
            text = try String(contentsOfFile: path, encoding: .utf8)
        } catch {
            throw Error("can't read \(path): \(error.localizedDescription)")
        }
        return try parse(text, baseDirectory: (path as NSString).deletingLastPathComponent, home: home)
    }

    /// Parses the config, a small subset of TOML:
    ///
    ///     roots = ["~/repos"]          # folders to scan (default ~/repos)
    ///     exclude = ["scratch"]  # repo folders to skip (default none)
    ///     list = "ledgerdemain"        # Reminders list (default ledgerdemain)
    ///
    /// Relative roots are taken from `baseDirectory`; `~` is `home`.
    public static func parse(_ text: String, baseDirectory: String, home: String) throws -> Config {
        var config = defaults(home: home)
        var seen = Set<String>()
        var number = 0
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            number += 1
            let line = stripComment(String(raw)).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") {
                throw Error(number, "tables aren't supported; use roots, exclude and list")
            }
            guard let eq = line.firstIndex(of: "=") else {
                throw Error(number, "expected key = value")
            }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard seen.insert(key).inserted else { throw Error(number, "\(key) is set twice") }
            switch key {
            case "roots":
                let roots = try parseStringArray(value, line: number)
                if roots.isEmpty { throw Error(number, "roots must list at least one folder") }
                config.roots = roots.map { expand($0, baseDirectory: baseDirectory, home: home) }
            case "exclude":
                config.exclude = try parseStringArray(value, line: number)
            case "list":
                config.list = try parseString(value, line: number)
                if config.list.isEmpty { throw Error(number, "list must not be empty") }
            default:
                throw Error(number, "unknown key \(key); expected roots, exclude or list")
            }
        }
        return config
    }

    static func expand(_ path: String, baseDirectory: String, home: String) -> String {
        var p = path
        if p == "~" { p = home } else if p.hasPrefix("~/") { p = home + p.dropFirst(1) }
        if !p.hasPrefix("/") { p = baseDirectory + "/" + p }
        return (p as NSString).standardizingPath
    }

    /// Drops a `#` comment that is not inside a quoted string.
    static func stripComment(_ line: String) -> String {
        var quote: Character?
        var escaped = false
        for (i, ch) in zip(line.indices, line) {
            if let q = quote {
                if escaped { escaped = false } else if ch == "\\" && q == "\"" { escaped = true } else if ch == q { quote = nil }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch == "#" {
                return String(line[..<i])
            }
        }
        return line
    }

    /// Parses a one-line array of strings: `["a", 'b']`.
    static func parseStringArray(_ value: String, line: Int) throws -> [String] {
        guard value.hasPrefix("["), value.hasSuffix("]") else {
            throw Error(line, "value must be a list of strings on one line, like [\"~/repos\"]")
        }
        var items: [String] = []
        var rest = value.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)[...]
        while !rest.isEmpty {
            guard let q = rest.first, q == "\"" || q == "'" else {
                throw Error(line, "list items must be quoted strings")
            }
            // Find the closing quote, skipping escapes in basic strings
            var end = rest.index(after: rest.startIndex)
            var escaped = false
            while end < rest.endIndex {
                let ch = rest[end]
                if escaped { escaped = false } else if ch == "\\" && q == "\"" { escaped = true } else if ch == q { break }
                end = rest.index(after: end)
            }
            guard end < rest.endIndex else { throw Error(line, "unterminated string") }
            items.append(try parseString(String(rest[...end]), line: line))
            rest = rest[rest.index(after: end)...].drop(while: { $0 == " " || $0 == "\t" })
            if rest.first == "," {
                rest = rest.dropFirst().drop(while: { $0 == " " || $0 == "\t" })
            } else if !rest.isEmpty {
                throw Error(line, "expected , between list items")
            }
        }
        return items
    }

    /// Parses a TOML basic ("...") or literal ('...') string.
    static func parseString(_ value: String, line: Int) throws -> String {
        guard let q = value.first, q == "\"" || q == "'", value.count >= 2, value.last == q else {
            throw Error(line, "value must be a quoted string")
        }
        let body = value.dropFirst().dropLast()
        if q == "'" {
            if body.contains("'") { throw Error(line, "unexpected ' in string") }
            return String(body)
        }
        var out = ""
        var escaped = false
        for ch in body {
            if escaped {
                switch ch {
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                case "n": out.append("\n")
                case "t": out.append("\t")
                default: throw Error(line, "unsupported escape \\\(ch)")
                }
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "\"" {
                throw Error(line, "unexpected \" in string")
            } else {
                out.append(ch)
            }
        }
        if escaped { throw Error(line, "string ends with a backslash") }
        return out
    }
}
