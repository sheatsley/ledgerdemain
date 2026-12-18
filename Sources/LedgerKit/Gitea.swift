import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Reads issues from a Gitea server. Only ever sends GET requests.
public struct GiteaClient: IssueSource {
    public let name: String
    public let label: String
    private let api: String
    private let token: String
    private let send: Send
    private static let maxPages = 100

    /// `server` is the address from the settings, such as
    /// `https://gitea.example.com`.
    public init(server: String, label: String, token: String, send: @escaping Send = HTTP.send) {
        name = Source.name(of: server)
        self.label = label
        api = server + "/api/v1"
        self.token = token
        self.send = send
    }

    public func waitingIssues() throws -> [RemoteIssue] {
        var found: [IssueRef: RemoteIssue] = [:]
        for page in 1...Self.maxPages {
            let (status, body) = try get("/repos/issues/search", [
                ("type", "issues"), ("state", "open"), ("labels", label), ("limit", "50"), ("page", "\(page)"),
            ])
            try check(status)
            let answers: [Answer] = try HTTP.decode(body, from: name)
            if answers.isEmpty { return sortedIssues(found) }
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
