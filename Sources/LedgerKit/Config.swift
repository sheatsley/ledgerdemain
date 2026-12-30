import Foundation

/// One place to read issues from.
public struct Source: Equatable {
    public enum Service: String, CaseIterable {
        case gitea, github

        public var title: String { self == .github ? "GitHub" : "Gitea" }
    }

    public var service: Service
    /// The server's https address without a trailing slash, such as
    /// `https://gitea.example.com`; `https://github.com` for GitHub.
    public var server: String
    /// The label that marks an issue as waiting on you.
    public var label: String
    /// Repos to skip, as `<repo>` or `<owner>/<repo>`.
    public var exclude: [String]
    /// Gitea only: the users and organizations whose repos to read; empty for
    /// every repo the token can see.
    public var owners: [String]

    public static let gitHubServer = "https://github.com"

    public init(service: Service, server: String? = nil, label: String, exclude: [String] = [], owners: [String] = []) {
        self.service = service
        self.server = service == .github ? Source.gitHubServer : server ?? ""
        self.label = label
        self.exclude = exclude
        self.owners = owners
    }

    /// The server as reminder keys and the keychain name it: the address
    /// without `https://`, such as `github.com`.
    public var name: String { Source.name(of: server) }

    public static func name(of server: String) -> String {
        server.hasPrefix("https://") ? String(server.dropFirst(8)) : server
    }

    /// Checks a label typed in the setup window or the file.
    public static func checkLabel(_ label: String) throws -> String {
        let label = label.trimmingCharacters(in: .whitespaces)
        // The APIs separate labels with commas
        if label.isEmpty || label.contains(",") { throw Config.Error("the label must be one label, without commas") }
        return label
    }

    /// Checks a server address typed in the setup window or the file, and
    /// gives its one spelling: https, lowercase host, no trailing slash.
    public static func checkServer(_ value: String) throws -> String {
        try Config.parseServer(value.trimmingCharacters(in: .whitespaces), line: nil)
    }
}

/// Settings from the config file. The setup window writes it too.
public struct Config: Equatable {
    /// Where to read issues from. Each source's `name` appears once.
    public var sources: [Source]
    /// The Reminders list every reminder goes to.
    public var list: String

    public static let defaultList = "ledgerdemain"

    public init(sources: [Source] = [], list: String = Config.defaultList) {
        self.sources = sources
        self.list = list
    }

    public struct Error: DescribedError {
        public var description: String
        init(_ line: Int?, _ message: String) { description = line.map { "line \($0): \(message)" } ?? message }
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

    /// The one config file where sign-ins are kept in a keychain:
    /// `~/.config/ledgerdemain/config.toml`, in the account's own home folder
    /// whatever the environment says. The stored sign-ins are only for the
    /// sources set up in this file.
    public static func fixedPath(home: String = accountHome()) -> String {
        defaultPath(environment: [:], home: home)
    }

    /// The home folder in the user database, not `$HOME`.
    public static func accountHome() -> String {
        guard let entry = getpwuid(getuid()), let home = entry.pointee.pw_dir else { return NSHomeDirectory() }
        return String(cString: home)
    }

    /// Loads the config file, or the defaults (no sources) when `path` doesn't exist and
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
    ///     list = "ledgerdemain"            # Reminders list (default ledgerdemain)
    ///
    ///     [[source]]
    ///     service = "gitea"                # gitea or github
    ///     server = "https://gitea.example.com"  # Gitea only
    ///     label = "waiting-on-me"          # issues with this label
    ///     owners = ["me", "my-org"]        # Gitea only: whose repos to read (default all)
    ///     exclude = ["scratch"]            # repos to skip (default none)
    ///
    /// The short form, with `server`, `label`, `owners` and `exclude` at the top and no
    /// `[[source]]`, is one Gitea source.
    public static func parse(_ text: String) throws -> Config {
        var config = Config()
        // Keys of the top (index 0) and of each source after it, with the
        // line of the table's heading
        var tables: [(line: Int, values: [String: (line: Int, value: String)])] = [(0, [:])]
        var number = 0
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            number += 1
            let line = stripComment(String(raw)).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") {
                guard line.replacingOccurrences(of: " ", with: "") == "[[source]]" else {
                    throw Error(number, "the only table is [[source]]")
                }
                tables.append((number, [:]))
                continue
            }
            guard let eq = line.firstIndex(of: "=") else {
                throw Error(number, "expected key = value")
            }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard tables[tables.count - 1].values[key] == nil else { throw Error(number, "\(key) is set twice") }
            tables[tables.count - 1].values[key] = (number, value)
        }

        var top = tables.removeFirst().values
        if let (line, value) = top.removeValue(forKey: "list") {
            config.list = try parseString(value, line: line)
            if config.list.isEmpty { throw Error(line, "list must not be empty") }
        }
        if let (line, _) = top["roots"] {
            throw Error(line, "roots is no longer used, since ledgerdemain reads issues from Gitea and GitHub; set up a source instead")
        }
        if !top.isEmpty {
            // The short form: one Gitea source
            if let (line, _) = top.first(where: { !["server", "label", "owners", "exclude"].contains($0.key) })?.value {
                throw Error(line, "unknown key; expected list, or [[source]]")
            }
            if let table = tables.first { throw Error(table.line, "put server, label, owners and exclude in a [[source]] too") }
            top["service"] = (0, "\"gitea\"")
            tables = [(0, top)]
        }
        for (heading, values) in tables {
            config.sources.append(try parseSource(values, heading: heading))
        }
        var names = Set<String>()
        for source in config.sources where !names.insert(source.name).inserted {
            throw Error("\(source.name) is set up twice")
        }
        return config
    }

    private static func parseSource(_ values: [String: (line: Int, value: String)], heading: Int) throws -> Source {
        var values = values
        func take(_ key: String) -> (line: Int, value: String)? { values.removeValue(forKey: key) }
        guard let service = take("service") else { throw Error(heading, "a source needs service = \"gitea\" or \"github\"") }
        guard let kind = Source.Service(rawValue: try parseString(service.value, line: service.line)) else {
            throw Error(service.line, "service must be \"gitea\" or \"github\"")
        }
        var server: String?
        if let (line, value) = take("server") {
            server = try parseServer(try parseString(value, line: line), line: line)
            if kind == .github && server != Source.gitHubServer { throw Error(line, "a GitHub source has no server") }
        } else if kind == .gitea {
            throw Error(heading, "a Gitea source needs server = \"https://…\"")
        }
        guard let label = take("label") else { throw Error(heading, "a source needs label = \"…\", such as \"waiting-on-me\"") }
        let checked: String
        do { checked = try Source.checkLabel(try parseString(label.value, line: label.line)) } catch let error as Error {
            throw Error(label.line, error.description)
        }
        let exclude = try take("exclude").map { try parseStringArray($0.value, line: $0.line) } ?? []
        var owners: [String] = []
        if let (line, value) = take("owners") {
            if kind == .github { throw Error(line, "a GitHub source has no owners; its GitHub App is installed on the accounts to read") }
            owners = try parseStringArray(value, line: line)
            if owners.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty || $0.contains("/") }) {
                throw Error(line, "owners are names of users or organizations, like [\"octo\"]")
            }
        }
        if let (line, _) = values.first?.value { throw Error(line, "unknown key; a source has service, server, label, owners and exclude") }
        return Source(service: kind, server: server, label: checked, exclude: exclude, owners: owners)
    }

    /// The config as the setup window writes it.
    public var text: String {
        var lines = ["# Ledgerdemain's settings. Its settings window rewrites this file."]
        if list != Config.defaultList { lines += ["", "list = \(Config.quote(list))"] }
        for source in sources {
            lines += ["", "[[source]]", "service = \(Config.quote(source.service.rawValue))"]
            if source.service == .gitea { lines.append("server = \(Config.quote(source.server))") }
            lines.append("label = \(Config.quote(source.label))")
            if !source.owners.isEmpty { lines.append("owners = [\(source.owners.map(Config.quote).joined(separator: ", "))]") }
            if !source.exclude.isEmpty { lines.append("exclude = [\(source.exclude.map(Config.quote).joined(separator: ", "))]") }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Writes the config, creating its folder.
    public func save(path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    static func quote(_ text: String) -> String {
        var out = "\""
        for ch in text {
            switch ch {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            default: out.append(ch)
            }
        }
        return out + "\""
    }

    /// Checks the server's address and drops its trailing slash. It must use
    /// https, since the token goes with every request.
    static func parseServer(_ value: String, line: Int?) throws -> String {
        var address = value
        while address.hasSuffix("/") { address.removeLast() }
        guard var parts = URLComponents(string: address), parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.query == nil, parts.fragment == nil else {
            throw Error(line, "the server must be an https address, like \"https://gitea.example.com\"")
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
