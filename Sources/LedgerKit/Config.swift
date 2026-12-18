import Foundation

/// Settings from the config file. `server` and `label` have no default.
public struct Config: Equatable {
    /// The Gitea server's address without a trailing slash, such as
    /// `https://gitea.example.com`. Nil until it is set.
    public var server: String?
    /// The label that marks an issue as waiting on you. Nil until it is set.
    public var label: String?
    /// Repos to skip, as `<repo>` or `<owner>/<repo>`.
    public var exclude: [String]
    /// The Reminders list every reminder goes to.
    public var list: String

    public static let defaultList = "ledgerdemain"

    public init(server: String? = nil, label: String? = nil, exclude: [String] = [], list: String = Config.defaultList) {
        self.server = server
        self.label = label
        self.exclude = exclude
        self.list = list
    }

    public struct Error: DescribedError {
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
    public static func load(path: String, required: Bool = false) throws -> Config {
        guard FileManager.default.fileExists(atPath: path) else {
            if required { throw Error("no config file at \(path)") }
            return Config()
        }
        let text: String
        do {
            text = try String(contentsOfFile: path, encoding: .utf8)
        } catch {
            throw Error("can't read \(path): \(error.localizedDescription)")
        }
        return try parse(text)
    }

    /// Parses the config, a small subset of TOML:
    ///
    ///     server = "https://gitea.example.com"  # the Gitea server
    ///     label = "waiting-on-me"               # issues with this label
    ///     exclude = ["scratch"]                 # repos to skip (default none)
    ///     list = "ledgerdemain"                 # Reminders list (default ledgerdemain)
    public static func parse(_ text: String) throws -> Config {
        var config = Config()
        var seen = Set<String>()
        var number = 0
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            number += 1
            let line = stripComment(String(raw)).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") {
                throw Error(number, "tables aren't supported; use server, label, exclude and list")
            }
            guard let eq = line.firstIndex(of: "=") else {
                throw Error(number, "expected key = value")
            }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard seen.insert(key).inserted else { throw Error(number, "\(key) is set twice") }
            switch key {
            case "server":
                config.server = try parseServer(try parseString(value, line: number), line: number)
            case "roots":
                throw Error(number, "roots is no longer used, since ledgerdemain reads issues from a Gitea server; replace it with server")
            case "label":
                let label = try parseString(value, line: number)
                // Gitea's API separates labels with commas
                if label.isEmpty || label.contains(",") { throw Error(number, "label must be one label, without commas") }
                config.label = label
            case "exclude":
                config.exclude = try parseStringArray(value, line: number)
            case "list":
                config.list = try parseString(value, line: number)
                if config.list.isEmpty { throw Error(number, "list must not be empty") }
            default:
                throw Error(number, "unknown key \(key); expected server, label, exclude or list")
            }
        }
        return config
    }

    /// Checks the server's address and drops its trailing slash. It must use
    /// https, since the token goes with every request.
    static func parseServer(_ value: String, line: Int) throws -> String {
        var address = value
        while address.hasSuffix("/") { address.removeLast() }
        guard var parts = URLComponents(string: address), parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.query == nil, parts.fragment == nil else {
            throw Error(line, "server must be an https address, like \"https://gitea.example.com\"")
        }
        // One spelling per server, since it is part of each reminder's key
        parts.scheme = "https"
        parts.host = host.lowercased()
        if parts.port == 443 { parts.port = nil }
        return parts.string ?? address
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
            throw Error(line, "value must be a list of strings on one line, like [\"scratch\"]")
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
