import Foundation
import Testing
@testable import LedgerKit

struct ConfigTests {
    func parse(_ text: String) throws -> Config { try Config.parse(text) }

    @Test func defaults() throws {
        #expect(try parse("") == Config(sources: [], list: "ledgerdemain"))
        #expect(try parse("# only a comment\n\n") == Config())
    }

    @Test func sources() throws {
        let config = try parse("""
        list = "Waiting # on me"

        [[source]]
        service = "gitea"
        server = "HTTPS://Gitea.example.com:3000/"  # the server
        label = "needs #me"
        exclude = ["scratch", 'me/a#b', "old \\"one\\""]

        [[ source ]]
        service = "github"
        label = 'waiting-on-me'
        """)
        #expect(config == Config(sources: [
            Source(service: .gitea, server: "https://gitea.example.com:3000", label: "needs #me",
                   exclude: ["scratch", "me/a#b", "old \"one\""]),
            Source(service: .github, label: "waiting-on-me"),
        ], list: "Waiting # on me"))
        #expect(config.sources.map(\.name) == ["gitea.example.com:3000", "github.com"])
    }

    @Test func shortForm() throws {
        let config = try parse("""
        server = "https://gitea.example.com"
        label = "waiting-on-me"
        exclude = ["scratch"]
        """)
        #expect(config.sources == [Source(service: .gitea, server: "https://gitea.example.com", label: "waiting-on-me", exclude: ["scratch"])])
    }

    @Test func writtenFileReadsBack() throws {
        let config = Config(sources: [
            Source(service: .gitea, server: "https://g.example/git", label: "a \"b\" \\ c", exclude: ["x", "me/y"], owners: ["me", "my-org"]),
            Source(service: .github, label: "waiting-on-me"),
        ], list: "Mine")
        #expect(try parse(config.text) == config)
        #expect(try parse(Config().text) == Config())
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path + "/sub/config.toml"
        defer { try? FileManager.default.removeItem(atPath: ((path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent) }
        try config.save(path: path)
        #expect(try Config.load(path: path) == config)
    }

    @Test func rootsExplainsTheChange() {
        #expect { try parse("roots = [\"~/repos\"]") } throws: { "\($0)".contains("no longer used") }
    }

    @Test func checks() throws {
        #expect(try Source.checkServer(" https://G.example:443/ ") == "https://g.example")
        #expect(try Source.checkLabel(" waiting ") == "waiting")
        #expect(throws: (any Error).self) { try Source.checkServer("g.example") }
    }

    @Test func errors() {
        let gitea = "[[source]]\nservice = \"gitea\"\nlabel = \"l\"\n"
        let bad = [
            "[ledger]",                              // other tables
            "[[source]]\nlabel = \"l\"",              // no service
            "[[source]]\nservice = \"gitlab\"\nlabel = \"l\"",  // unknown service
            gitea,                                   // Gitea without server
            "[[source]]\nservice = \"github\"",       // no label
            "[[source]]\nservice = \"github\"\nserver = \"https://g.example\"\nlabel = \"l\"",  // GitHub elsewhere
            "[[source]]\nservice = \"github\"\nlabel = \"l\"\n[[source]]\nservice = \"github\"\nlabel = \"m\"",  // twice
            "[[source]]\nservice = \"github\"\nlabel = \"l\"\nlist = \"x\"",  // list inside a source
            "server = \"https://g.example\"\nlabel = \"l\"\n[[source]]\nservice = \"github\"\nlabel = \"m\"",  // both forms
            "server = \"https://g.example\"",        // short form without label
            "label = \"l\"",                         // short form without server
            gitea + "server = \"http://g.example\"",   // not https
            gitea + "server = \"https://\"",           // no host
            gitea + "server = \"https://a:b@g\"",      // credentials
            "[[source]]\nservice = \"github\"\nlabel = \"\"",     // empty label
            "[[source]]\nservice = \"github\"\nlabel = \"a,b\"",  // two labels
            "[[source]]\nservice = \"github\"\nlabel = \"l\"\nexclude = \"a\"",  // not a list
            "[[source]]\nservice = \"github\"\nlabel = \"l\"\nexclude = [a]",      // unquoted
            "[[source]]\nservice = \"github\"\nlabel = \"l\"\nexclude = [\"a\" \"b\"]",  // missing comma
            "[[source]]\nservice = \"github\"\nlabel = \"l\"\nexclude = [\"a\"",  // unterminated list
            "[[source]]\nservice = \"github\"\nlabel = \"l\"\nexclude = [\"a]",   // unterminated string
            "[[source]]\nservice = \"github\"\nlabel = \"l\"\nowners = [\"me\"]",  // GitHub has none
            gitea + "server = \"https://g.example\"\nowners = [\"\"]",      // empty owner
            gitea + "server = \"https://g.example\"\nowners = [\"me/a\"]",  // a repo
            "list = \"\"",                 // empty list name
            "list = x",                    // unquoted
            "lsit = \"x\"",                // typo
            "list = \"a\"\nlist = \"b\"",  // twice
            "list = \"a\\q\"",             // bad escape
            "list",                        // no value
        ]
        for text in bad {
            #expect(throws: (any Error).self, Comment(rawValue: text)) { try parse(text) }
        }
    }

    @Test func loadMissingFile() throws {
        let path = "/nonexistent/ledgerdemain/config.toml"
        #expect(try Config.load(path: path) == Config())
        #expect(throws: (any Error).self) { try Config.load(path: path, required: true) }
    }

    @Test func defaultPaths() {
        #expect(Config.defaultPath(environment: [:], home: "/h") == "/h/.config/ledgerdemain/config.toml")
        #expect(Config.defaultPath(environment: ["XDG_CONFIG_HOME": "/x"], home: "/h") == "/x/ledgerdemain/config.toml")
        #expect(Config.defaultPath(environment: ["LEDGERDEMAIN_CONFIG": "/c.toml", "XDG_CONFIG_HOME": "/x"], home: "/h") == "/c.toml")
        #expect(SyncRecord.defaultPath(environment: [:], home: "/h") == "/h/.local/state/ledgerdemain/last-sync.json")
    }

    @Test func fixedPath() {
        #expect(Config.fixedPath(home: "/h") == "/h/.config/ledgerdemain/config.toml")
        #expect(Config.fixedPath() == Config.accountHome() + "/.config/ledgerdemain/config.toml")
        #expect(Config.accountHome().hasPrefix("/"))
    }
}
