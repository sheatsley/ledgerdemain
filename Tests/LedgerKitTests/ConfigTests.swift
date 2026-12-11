import Foundation
import Testing
@testable import LedgerKit

struct ConfigTests {
    func parse(_ text: String) throws -> Config {
        try Config.parse(text, baseDirectory: "/cfg", home: "/Users/r")
    }

    @Test func defaults() throws {
        let expected = Config(roots: ["/Users/r/repos"], exclude: [], list: "ledgerdemain")
        #expect(try parse("") == expected)
        #expect(try parse("# only a comment\n\n") == expected)
        #expect(Config.defaults(home: "/Users/r") == expected)
    }

    @Test func allKeys() throws {
        let config = try parse("""
        roots = ["~/repos", 'work', "/srv/a#b"]  # scan these
        exclude = ["scratch", "old \\"one\\""]
        list = "Waiting # on me"
        """)
        #expect(config == Config(roots: ["/Users/r/repos", "/cfg/work", "/srv/a#b"],
                                      exclude: ["scratch", "old \"one\""], list: "Waiting # on me"))
    }

    @Test func emptyExclude() throws {
        #expect(try parse("exclude = []").exclude == [])
    }

    @Test func errors() {
        let bad = [
            "[ledger]",                    // tables
            "roots = \"~/repos\"",         // not a list
            "roots = []",                  // empty roots
            "roots = [~/repos]",           // unquoted
            "roots = [\"a\" \"b\"]",       // missing comma
            "roots = [\"a\"",              // unterminated list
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
        #expect(try Config.load(path: path, home: "/h") == Config.defaults(home: "/h"))
        #expect(throws: (any Error).self) { try Config.load(path: path, required: true, home: "/h") }
    }

    @Test func defaultPaths() {
        #expect(Config.defaultPath(environment: [:], home: "/h") == "/h/.config/ledgerdemain/config.toml")
        #expect(Config.defaultPath(environment: ["XDG_CONFIG_HOME": "/x"], home: "/h") == "/x/ledgerdemain/config.toml")
        #expect(Config.defaultPath(environment: ["LEDGERDEMAIN_CONFIG": "/c.toml", "XDG_CONFIG_HOME": "/x"], home: "/h") == "/c.toml")
        #expect(SyncRecord.defaultPath(environment: [:], home: "/h") == "/h/.local/state/ledgerdemain/last-sync.json")
    }
}
