import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Reads issues from a Gitea server. Only ever sends GET requests.
public struct GiteaClient: IssueSource {
    public let name: String
    public let label: String
    private let owners: [String]
    private let accounts: OwnerAccounts
    private let api: String
    private let token: String
    private let send: Send
    private static let maxPages = 100

    /// `server` is the address from the settings, such as
    /// `https://gitea.example.com`. `owners` limits the search to the repos of
    /// these users and organizations; none means every repo the token can
    /// see, which includes everybody's public ones. `accounts` remembers who
    /// they are.
    public init(server: String, label: String, owners: [String] = [], accounts: OwnerAccounts, token: String, send: @escaping Send = HTTP.send) {
        name = Source.name(of: server)
        self.label = label
        self.owners = owners
        self.accounts = accounts
        api = server + "/api/v1"
        self.token = token
        self.send = send
    }

    /// Checks that the token has the permission to read users, which every
    /// new token must have. Without `owners`, reading issues doesn't need it.
    public func checkUserPermission() throws {
        _ = try account("/user")
    }

    /// An account's ID, or nil when the server has none at this path. A
    /// renamed account's old name redirects, so it counts as none.
    private func account(_ path: String) throws -> Int? {
        struct Account: Decodable { var id: Int }
        let (status, body) = try get(path)
        switch status {
        case 301, 302, 307, 308, 404: return nil
        case 403: throw SourceError.needsUserPermission(name)
        default:
            try check(status)
            return (try HTTP.decode(body, from: name) as Account).id
        }
    }

    public func waitingIssues() throws -> [RemoteIssue] {
        // Organizations are accounts too
        try accounts.check(owners.map { owner in
            guard let id = try account("/users/\(HTTP.escape(owner))") else { throw SourceError.unknownOwner(name, owner) }
            return (owner, id)
        }, on: name)
        var found: [IssueRef: RemoteIssue] = [:]
        // Each owner has a search, and a page limit, of its own, so nobody
        // else's issues can fill it
        if owners.isEmpty { try search(owner: nil, into: &found) }
        for owner in owners { try search(owner: owner, into: &found) }
        return sortedIssues(found.filter { isCovered($0.key, by: owners) })
    }

    private func search(owner: String?, into found: inout [IssueRef: RemoteIssue]) throws {
        for page in 1...Self.maxPages {
            let (status, body) = try get("/repos/issues/search", [
                ("type", "issues"), ("state", "open"), ("labels", label), ("limit", "50"), ("page", "\(page)"),
            ] + (owner.map { [("owner", $0)] } ?? []))
            if let owner, status == 400 { throw SourceError.unknownOwner(name, owner) }
            try check(status)
            let answers: [Answer] = try HTTP.decode(body, from: name)
            if answers.isEmpty { return }
            // Gitea ignores a label that exists nowhere and returns every
            // issue, so check the label here too
            for issue in answers.map({ $0.issue(on: name) }) where issue.isWaiting(label: label) { found[issue.ref] = issue }
        }
        throw SourceError.tooManyPages(name)
    }

    public func lookUp(_ ref: IssueRef) throws -> IssueLookup {
        let (status, body) = try get("/repos/\(HTTP.escape(ref.owner))/\(HTTP.escape(ref.repo))/issues/\(ref.number)")
        switch status {
        case 301, 302, 307, 308: return .ended
        case 403, 404: return .missing
        default:
            try check(status)
            let issue = (try HTTP.decode(body, from: name) as Answer).issue(on: name)
            return issue.isWaiting(label: label) && issue.ref == ref ? .waiting : .ended
        }
    }

    private func get(_ path: String, _ query: [(String, String)] = []) throws -> (status: Int, body: Data) {
        try send(try HTTP.request(api + path, query: query,
                                  headers: ["Authorization": "token \(token)", "Accept": "application/json"]))
    }

    private func check(_ status: Int) throws {
        switch status {
        case 200: return
        case 401: throw SourceError.unauthorized(name)
        case 403: throw SourceError.forbidden(name)
        default: throw SourceError.status(name, status)
        }
    }

    /// An issue as Gitea's API returns it, without the fields nothing reads.
    struct Answer: Decodable {
        struct Label: Decodable { var name: String }
        struct Repository: Decodable { var name: String; var owner: String }

        var number: Int
        var title: String
        var html_url: String
        var state: String
        var labels: [Label]?
        var repository: Repository

        func issue(on server: String) -> RemoteIssue {
            RemoteIssue(ref: IssueRef(server: server, owner: repository.owner, repo: repository.name, number: number),
                        title: title, url: html_url, labels: (labels ?? []).map(\.name), isOpen: state == "open")
        }
    }
}
