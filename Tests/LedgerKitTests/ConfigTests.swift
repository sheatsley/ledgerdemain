import XCTest
@testable import LedgerKit

final class ConfigTests: XCTestCase {
    func parse(_ text: String) throws -> Config {
        try Config.parse(text, baseDirectory: "/cfg", home: "/Users/r")
    }

    func testDefaults() throws {
        let expected = Config(roots: ["/Users/r/repos"], exclude: [], list: "ledgerdemain")
        XCTAssertEqual(try parse(""), expected)
        XCTAssertEqual(try parse("# only a comment\n\n"), expected)
        XCTAssertEqual(Config.defaults(home: "/Users/r"), expected)
    }

    func testAllKeys() throws {
        let config = try parse("""
        roots = ["~/repos", 'work', "/srv/a#b"]  # scan these
        exclude = ["scratch", "old \\"one\\""]
        list = "Waiting # on me"
        """)
        XCTAssertEqual(config, Config(roots: ["/Users/r/repos", "/cfg/work", "/srv/a#b"],
                                      exclude: ["scratch", "old \"one\""], list: "Waiting # on me"))
    }

    func testEmptyExclude() throws {
        XCTAssertEqual(try parse("exclude = []").exclude, [])
    }

    func testErrors() {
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
            XCTAssertThrowsError(try parse(text), text)
        }
    }

    func testLoadMissingFile() throws {
        let path = "/nonexistent/ledgerdemain/config.toml"
        XCTAssertEqual(try Config.load(path: path, home: "/h"), Config.defaults(home: "/h"))
        XCTAssertThrowsError(try Config.load(path: path, required: true, home: "/h"))
    }

    func testDefaultPaths() {
        XCTAssertEqual(Config.defaultPath(environment: [:], home: "/h"), "/h/.config/ledgerdemain/config.toml")
        XCTAssertEqual(Config.defaultPath(environment: ["XDG_CONFIG_HOME": "/x"], home: "/h"), "/x/ledgerdemain/config.toml")
        XCTAssertEqual(Config.defaultPath(environment: ["LEDGERDEMAIN_CONFIG": "/c.toml", "XDG_CONFIG_HOME": "/x"], home: "/h"), "/c.toml")
        XCTAssertEqual(SyncRecord.defaultPath(environment: [:], home: "/h"), "/h/.local/state/ledgerdemain/last-sync.json")
    }
}
