import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import LedgerKit

/// For sources without owners, which have nothing to remember.
let noAccounts = OwnerAccounts(path: "/nonexistent/owners.json")

/// Answers requests from a list, and keeps what was asked.
final class FakeServer {
    var answers: [(status: Int, body: String)]
    var requests: [URLRequest] = []

    init(_ answers: [(status: Int, body: String)]) { self.answers = answers }

    var send: Send {
        { request in
            self.requests.append(request)
            let answer = self.answers.removeFirst()
            return (answer.status, Data(answer.body.utf8))
        }
    }

    var client: GiteaClient {
        GiteaClient(server: "https://g.example", label: "waiting-on-me", accounts: noAccounts, token: "secret", send: send)
    }

    var urls: [String] { requests.map { $0.url!.absoluteString } }
}

struct GiteaTests {
    /// An issue as Gitea 1.27 returns it, without the fields nothing reads.
    func json(_ repo: String, _ number: Int, labels: [String] = ["waiting-on-me"], state: String = "open") -> String {
        let labelList = labels.map { #"{"id": 1, "name": "\#($0)", "color": "d93f0b"}"# }.joined(separator: ",")
        return """
        {"id": 9, "number": \(number), "title": "Issue \(number)", "state": "\(state)", "labels": [\(labelList)],
         "html_url": "https://g.example/me/\(repo)/issues/\(number)", "pull_request": null,
         "repository": {"id": 3, "name": "\(repo)", "owner": "me", "full_name": "me/\(repo)"}}
        """
    }

    func ref(_ repo: String, _ number: Int) -> IssueRef { IssueRef(server: "g.example", owner: "me", repo: repo, number: number) }

    @Test func readsEveryPageAndSorts() throws {
        let server = FakeServer([
            (200, "[\(json("b", 2, labels: ["waiting-on-me", "decide"])), \(json("a", 10))]"),
            (200, "[\(json("a", 9)), \(json("a", 10))]"),  // 10 again: the pages shifted
            (200, "[]"),
        ])
        let issues = try server.client.waitingIssues()
        #expect(issues.map(\.ref) == [ref("a", 9), ref("a", 10), ref("b", 2)])
        #expect(issues[2] == RemoteIssue(ref: ref("b", 2), title: "Issue 2", url: "https://g.example/me/b/issues/2",
                                   labels: ["waiting-on-me", "decide"]))
        #expect(server.requests.map { $0.url!.absoluteString } == (1...3).map {
            "https://g.example/api/v1/repos/issues/search?type=issues&state=open&labels=waiting-on-me&limit=50&page=\($0)"
        })
        #expect(server.requests[0].value(forHTTPHeaderField: "Authorization") == "token secret")
    }

    @Test func dropsIssuesWithoutTheLabel() throws {
        // What Gitea answers when no repo has the label
        let server = FakeServer([(200, "[\(json("a", 1, labels: [])), \(json("a", 2, labels: ["todo"]))]"), (200, "[]")])
        #expect(try server.client.waitingIssues() == [])
    }

    /// Runs with an empty record of accounts, and removes it.
    func withAccounts(_ body: (OwnerAccounts) throws -> Void) throws {
        let folder = NSTemporaryDirectory() + "ledgerdemain-" + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: folder) }
        try body(OwnerAccounts(path: folder + "/state/owners.json"))
    }

    func client(_ owners: [String], _ accounts: OwnerAccounts, _ server: FakeServer) -> GiteaClient {
        GiteaClient(server: "https://g.example", label: "waiting-on-me", owners: owners, accounts: accounts, token: "secret", send: server.send)
    }

    @Test func readsOnlyTheOwnersRepos() throws {
        try withAccounts { accounts in
            // The server is asked for each owner, and an answer about anyone else is dropped
            let stray = json("theirs", 5).replacingOccurrences(of: #""owner": "me""#, with: #""owner": "them""#)
            let server = FakeServer([(200, #"{"id": 7}"#), (200, #"{"id": 8}"#), (200, "[\(json("a", 1)), \(stray)]"), (200, "[]"), (200, "[]")])
            let issues = try client(["Me", "org"], accounts, server).waitingIssues()
            #expect(issues.map(\.ref) == [ref("a", 1)])
            #expect(server.urls.prefix(2) == ["https://g.example/api/v1/users/Me", "https://g.example/api/v1/users/org"])
            #expect(server.urls.dropFirst(2).map { $0.components(separatedBy: "&page=")[1] } == ["1&owner=Me", "2&owner=Me", "1&owner=org"])

            // An owner that doesn't exist, or was renamed, must not pass for one without issues
            for status in [404, 307] {
                #expect(throws: SourceError.unknownOwner("g.example", "nobody")) {
                    try client(["nobody"], accounts, FakeServer([(status, "{}")])).waitingIssues()
                }
            }
        }
    }

    @Test func readsNothingFromAnotherAccountWithAnOwnersName() throws {
        func answers(_ id: Int) -> FakeServer { FakeServer([(200, "{\"id\": \(id)}"), (200, "[]")]) }
        try withAccounts { accounts in
            _ = try client(["me"], accounts, answers(7)).waitingIssues()
            _ = try client(["Me"], accounts, answers(7)).waitingIssues()
            for _ in 1...2 {
                let server = answers(8)
                #expect(throws: SourceError.ownerChanged("g.example", "me")) { try client(["me"], accounts, server).waitingIssues() }
                #expect(server.requests.count == 1)  // no search
            }
            // Another server's accounts are its own
            try accounts.check([("me", 8)], on: "h.example")

            // Removing the owner and adding it again accepts the account
            _ = try client([], accounts, FakeServer([(200, "[]")])).waitingIssues()
            _ = try client(["me"], accounts, answers(8)).waitingIssues()

            // A record that can't be read doesn't accept anyone
            try Data("x".utf8).write(to: URL(fileURLWithPath: accounts.path))
            #expect(throws: OwnerAccounts.Unreadable.self) { try client(["me"], accounts, answers(8)).waitingIssues() }
        }
    }

    @Test func needsTheUserPermission() throws {
        let missing = SourceError.needsUserPermission("g.example")
        let server = FakeServer([(403, "{}")])
        #expect(throws: missing) { try server.client.checkUserPermission() }
        #expect(server.urls == ["https://g.example/api/v1/user"])
        try FakeServer([(200, #"{"id": 7}"#)]).client.checkUserPermission()
        #expect(throws: SourceError.unauthorized("g.example")) { try FakeServer([(401, "{}")]).client.checkUserPermission() }
        // With owners, a sync needs it too
        try withAccounts { accounts in
            #expect(throws: missing) { try client(["me"], accounts, FakeServer([(403, "{}")])).waitingIssues() }
        }
    }

    @Test func searchErrors() {
        for (status, error) in [(401, SourceError.unauthorized("g.example")), (403, .forbidden("g.example")), (302, .status("g.example", 302)), (500, .status("g.example", 500))] {
            #expect(throws: error) { try FakeServer([(status, "{}")]).client.waitingIssues() }
        }
        #expect(throws: SourceError.self) { try FakeServer([(200, "<html>")]).client.waitingIssues() }
        // A later page that fails must not pass for a short list
        #expect(throws: SourceError.status("g.example", 502)) {
            try FakeServer([(200, "[\(json("a", 1))]"), (502, "")]).client.waitingIssues()
        }
    }

    @Test func lookUp() throws {
        func result(_ status: Int, _ body: String = "{}") throws -> IssueLookup {
            let server = FakeServer([(status, body)])
            defer { #expect(server.requests[0].url!.absoluteString == "https://g.example/api/v1/repos/me/a/issues/1") }
            return try server.client.lookUp(ref("a", 1))
        }
        #expect(try result(200, json("a", 1)) == .waiting)
        #expect(try result(200, json("a", 1, state: "closed")) == .ended)
        #expect(try result(200, json("a", 1, labels: ["todo"])) == .ended)
        #expect(try result(200, json("renamed", 1)) == .ended)
        #expect(try result(301) == .ended)
        #expect(try result(404) == .missing)
        #expect(throws: SourceError.unauthorized("g.example")) { try result(401) }
        #expect(throws: SourceError.status("g.example", 500)) { try result(500) }
    }

    @Test func keys() {
        #expect(ref("a.b", 12).key == "g.example/me/a.b/12")
        #expect(IssueRef(key: "g.example/me/a.b/12") == ref("a.b", 12))
        let nested = IssueRef(server: "g.example:3000/git", owner: "me", repo: "a", number: 1)
        #expect(IssueRef(key: nested.key) == nested)
        // Keys from ledger files
        for key in ["gtok/O-25", "gtok/#0123456789abcdef", "gtok/12", "g/me/a/O-1", "g/me/a/", "/me/a/1", "g//a/1", "me/a/1"] {
            #expect(IssueRef(key: key) == nil, Comment(rawValue: key))
        }
    }
}
