import Foundation
import Testing
@testable import LedgerKit

struct ConfigTests {
    func parse(_ text: String) throws -> Config { try Config.parse(text) }

    @Test func defaults() throws {
        let expected = Config(server: nil, exclude: [], list: "ledgerdemain")
        #expect(try parse("") == expected)
        #expect(try parse("# only a comment\n\n") == expected)
    }

    @Test func allKeys() throws {
        let config = try parse("""
        server = "https://Gitea.example.com:3000/"  # the server
        label = "needs #me"
        exclude = ["scratch", 'me/a#b', "old \\"one\\""]
        list = "Waiting # on me"
        """)
        #expect(config == Config(server: "https://gitea.example.com:3000", label: "needs #me",
                                 exclude: ["scratch", "me/a#b", "old \"one\""], list: "Waiting # on me"))
    }

    @Test func rootsExplainsTheChange() {
        #expect { try parse("roots = [\"~/repos\"]") } throws: { "\($0)".contains("no longer used") }
    }

    @Test func emptyExclude() throws {
        #expect(try parse("exclude = []").exclude == [])
    }

    @Test func errors() {
        let bad = [
            "[ledger]",                    // tables
            "server = \"http://g.example\"", // not https
            "label = \"\"",                // empty
            "label = \"a,b\"",             // two labels
            "server = \"gitea.example\"",  // no scheme
            "server = \"https://\"",       // no host
            "server = \"https://a:b@g\"",  // credentials
            "exclude = \"a\"",             // not a list
            "exclude = [a]",               // unquoted
            "exclude = [\"a\" \"b\"]",     // missing comma
            "exclude = [\"a\"",            // unterminated list
            "exclude = [\"a]",             // unterminated string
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
}
