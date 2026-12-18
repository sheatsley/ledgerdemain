import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import LedgerKit

struct GitHubTests {
    /// An issue as GitHub returns it in a list, without the fields nothing reads.
    func json(_ repo: String, _ number: Int, labels: [String] = ["waiting-on-me"], state: String = "open", pull: Bool = false,
              inList: Bool = true) -> String {
        let labelList = labels.map { #"{"id": 1, "name": "\#($0)", "color": "d93f0b"}"# }.joined(separator: ",")
        let repository = inList ? #", "repository": {"id": 3, "name": "\#(repo)", "full_name": "me/\#(repo)", "owner": {"login": "me"}}"# : ""
        return """
        {"id": 9, "number": \(number), "title": "Issue \(number)", "state": "\(state)", "labels": [\(labelList)],
         "html_url": "https://github.com/me/\(repo)/issues/\(number)",
         "repository_url": "https://api.github.com/repos/me/\(repo)"\(pull ? #", "pull_request": {"url": "x"}"# : "")\(repository)}
        """
    }

    func ref(_ repo: String, _ number: Int) -> IssueRef { IssueRef(server: "github.com", owner: "me", repo: repo, number: number) }

    func client(_ server: FakeServer) -> GitHubClient { GitHubClient(label: "waiting-on-me", token: "secret", send: server.send) }

    @Test func readsEveryPageWithoutPullRequests() throws {
        let server = FakeServer([
            (200, "[\(json("b", 2, labels: ["waiting-on-me", "decide"])), \(json("a", 10, pull: true))]"),
            (200, "[\(json("a", 9)), \(json("a", 11, labels: ["other"]))]"),
            (200, "[]"),
        ])
        let issues = try client(server).waitingIssues()
        #expect(issues.map(\.ref) == [ref("a", 9), ref("b", 2)])
        #expect(issues[1] == RemoteIssue(ref: ref("b", 2), title: "Issue 2", url: "https://github.com/me/b/issues/2",
                                          labels: ["waiting-on-me", "decide"]))
        #expect(server.urls == (1...3).map {
            "https://api.github.com/issues?filter=all&state=open&labels=waiting-on-me&per_page=100&page=\($0)"
        })
        #expect(server.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(server.requests[0].httpMethod == "GET")
    }

    @Test func errors() {
        #expect(throws: SourceError.unauthorized("github.com")) { try client(FakeServer([(401, "{}")])).waitingIssues() }
        #expect(throws: SourceError.forbidden("github.com")) { try client(FakeServer([(403, "{}")])).waitingIssues() }
    }

    @Test func lookUp() throws {
        func result(_ status: Int, _ body: String = "{}") throws -> IssueLookup {
            let server = FakeServer([(status, body)])
            defer { #expect(server.urls == ["https://api.github.com/repos/me/a/issues/1"]) }
            return try client(server).lookUp(ref("a", 1))
        }
        #expect(try result(200, json("a", 1, inList: false)) == .waiting)
        #expect(try result(200, json("a", 1, state: "closed", inList: false)) == .ended)
        #expect(try result(200, json("a", 1, labels: [], inList: false)) == .ended)
        #expect(try result(200, json("b", 1, inList: false)) == .ended)  // transferred and followed
        #expect(try result(301) == .ended)
        #expect(try result(410) == .ended)
        #expect(try result(404) == .missing)
        #expect(throws: SourceError.unauthorized("github.com")) { try result(401) }
    }

    @Test func signIn() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let server = FakeServer([
            (200, #"{"device_code": "dev", "user_code": "WDJB-MJHT", "verification_uri": "https://github.com/login/device", "expires_in": 900, "interval": 5}"#),
            (200, #"{"error": "authorization_pending"}"#),
            (200, #"{"error": "slow_down", "interval": 10}"#),
            (200, #"{"access_token": "ghu_a", "expires_in": 28800, "refresh_token": "ghr_r", "refresh_token_expires_in": 15897600, "token_type": "bearer", "scope": ""}"#),
        ])
        let signIn = GitHubSignIn(clientID: "Iv1", send: server.send, now: { start })
        let code = try signIn.start()
        #expect(code == GitHubSignIn.Code(deviceCode: "dev", userCode: "WDJB-MJHT", verificationURL: "https://github.com/login/device",
                                          interval: 5, expires: start.addingTimeInterval(900)))
        #expect(try signIn.poll(code, interval: 5) == .waiting(interval: 5))
        #expect(try signIn.poll(code, interval: 5) == .waiting(interval: 10))
        let token = GitHubToken(access: "ghu_a", refresh: "ghr_r", expires: start.addingTimeInterval(28800))
        #expect(try signIn.poll(code, interval: 10) == .signedIn(token))
        #expect(server.urls == [
            "https://github.com/login/device/code?client_id=Iv1",
            "https://github.com/login/oauth/access_token?client_id=Iv1&device_code=dev&grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code",
            "https://github.com/login/oauth/access_token?client_id=Iv1&device_code=dev&grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code",
            "https://github.com/login/oauth/access_token?client_id=Iv1&device_code=dev&grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code",
        ])
        #expect(server.requests.allSatisfy { $0.httpMethod == "POST" && $0.value(forHTTPHeaderField: "Authorization") == nil })
    }

    @Test func signInFailures() throws {
        let code = GitHubSignIn.Code(deviceCode: "d", userCode: "u", verificationURL: "v", interval: 5, expires: Date())
        for (error, failure) in [("expired_token", GitHubSignIn.Failure.expired), ("access_denied", .denied), ("device_flow_disabled", .refused("device_flow_disabled"))] {
            let signIn = GitHubSignIn(clientID: "Iv1", send: FakeServer([(200, #"{"error": "\#(error)"}"#)]).send)
            #expect(throws: failure) { try signIn.poll(code, interval: 5) }
        }
        #expect(throws: GitHubSignIn.Failure.notConfigured) { try GitHubSignIn(clientID: "", send: FakeServer([]).send).start() }
    }

    @Test func refresh() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let server = FakeServer([(200, #"{"access_token": "ghu_b", "expires_in": 28800, "refresh_token": "ghr_s"}"#),
                                 (200, #"{"error": "bad_refresh_token"}"#)])
        let signIn = GitHubSignIn(clientID: "Iv1", send: server.send, now: { now })
        let old = GitHubToken(access: "ghu_a", refresh: "ghr_r", expires: now.addingTimeInterval(60))
        #expect(old.needsRefresh(now: now))
        #expect(!(old.needsRefresh(now: now.addingTimeInterval(-3600))))
        #expect(!(GitHubToken(access: "a").needsRefresh(now: now)))
        let new = try signIn.refresh(old)
        #expect(new == GitHubToken(access: "ghu_b", refresh: "ghr_s", expires: now.addingTimeInterval(28800)))
        #expect(server.urls[0] == "https://github.com/login/oauth/access_token?client_id=Iv1&grant_type=refresh_token&refresh_token=ghr_r")
        #expect(throws: SourceError.unauthorized("github.com")) { try signIn.refresh(old) }
    }

    @Test func storedToken() {
        let token = GitHubToken(access: "ghu_a", refresh: "ghr_r", expires: Date(timeIntervalSince1970: 1_800_028_800))
        #expect(GitHubToken(stored: token.stored) == token)
        #expect(GitHubToken(stored: GitHubToken(access: "a").stored) == GitHubToken(access: "a"))
        #expect(GitHubToken(stored: "ghp_plain") == nil)
    }
}
