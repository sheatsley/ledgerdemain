import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The Ledgerdemain GitHub App, which people install on their accounts and
/// sign in to. It may only read issues (and the metadata that comes with it).
public enum GitHubApp {
    /// Not secret: the device flow needs no client secret.
    public static let clientID = "Iv23lijukT8bb528nIw6"
    /// Where people install the app on their account or organizations.
    public static let installURL = "https://github.com/apps/ledgerdemain-reminders/installations/new"
    public static var isConfigured: Bool { !clientID.isEmpty }
}

/// Reads issues from GitHub with a user token of the GitHub App. Only ever
/// sends GET requests.
public struct GitHubClient: IssueSource {
    public let name = "github.com"
    public let label: String
    private let token: String
    private let send: Send
    private static let api = "https://api.github.com"
    private static let maxPages = 100

    public init(label: String, token: String, send: @escaping Send = HTTP.send) {
        self.label = label
        self.token = token
        self.send = send
    }

    public func waitingIssues() throws -> [RemoteIssue] {
        var found: [IssueRef: RemoteIssue] = [:]
        for page in 1...Self.maxPages {
            let (status, body) = try get("/issues", [
                ("filter", "all"), ("state", "open"), ("labels", label), ("per_page", "100"), ("page", "\(page)"),
            ])
            try check(status)
            let answers: [Answer] = try HTTP.decode(body, from: name)
            if answers.isEmpty { return sortedIssues(found) }
            for answer in answers where answer.pull_request == nil {
                guard let issue = answer.issue(on: name), issue.isWaiting(label: label) else { continue }
                found[issue.ref] = issue
            }
        }
        throw SourceError.tooManyPages(name)
    }

    public func lookUp(_ ref: IssueRef) throws -> IssueLookup {
        let (status, body) = try get("/repos/\(HTTP.escape(ref.owner))/\(HTTP.escape(ref.repo))/issues/\(ref.number)")
        switch status {
        case 301, 302, 307, 308, 410: return .ended  // transferred, or deleted
        case 403, 404: return .missing
        default:
            try check(status)
            guard let issue = (try HTTP.decode(body, from: name) as Answer).issue(on: name) else {
                throw SourceError.unreadable(name, "an issue without its repository")
            }
            return issue.isWaiting(label: label) && issue.ref == ref ? .waiting : .ended
        }
    }

    private func get(_ path: String, _ query: [(String, String)] = []) throws -> (status: Int, body: Data) {
        try send(try HTTP.request(Self.api + path, query: query, headers: [
            "Authorization": "Bearer \(token)",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
        ]))
    }

    private func check(_ status: Int) throws {
        switch status {
        case 200: return
        case 401: throw SourceError.unauthorized(name)
        case 403: throw SourceError.forbidden(name)
        default: throw SourceError.status(name, status)
        }
    }

    /// An issue as GitHub's API returns it, without the fields nothing reads.
    struct Answer: Decodable {
        struct Label: Decodable { var name: String }
        struct Owner: Decodable { var login: String }
        struct Repository: Decodable { var name: String; var owner: Owner }
        struct PullRequest: Decodable {}

        var number: Int
        var title: String
        var html_url: String
        var state: String
        var labels: [Label]?
        /// In lists across repos; a single issue has only `repository_url`.
        var repository: Repository?
        var repository_url: String?
        var pull_request: PullRequest?

        func issue(on server: String) -> RemoteIssue? {
            let owner: String, repo: String
            if let repository {
                (owner, repo) = (repository.owner.login, repository.name)
            } else if let url = repository_url?.split(separator: "/"), url.count >= 2 {
                (owner, repo) = (String(url[url.count - 2]), String(url[url.count - 1]))
            } else {
                return nil
            }
            return RemoteIssue(ref: IssueRef(server: server, owner: owner, repo: repo, number: number),
                               title: title, url: html_url, labels: (labels ?? []).map(\.name), isOpen: state == "open")
        }
    }
}

/// A user token of the GitHub App. It expires after 8 hours and is renewed
/// with its refresh token, which lasts 6 months.
public struct GitHubToken: Codable, Equatable {
    public var access: String
    public var refresh: String?
    /// When `access` expires; nil if it doesn't.
    public var expires: Date?

    public init(access: String, refresh: String? = nil, expires: Date? = nil) {
        self.access = access
        self.refresh = refresh
        self.expires = expires
    }

    /// True when the token should be renewed before it is used.
    public func needsRefresh(now: Date = Date()) -> Bool {
        guard let expires, refresh != nil else { return false }
        return expires.timeIntervalSince(now) < 300
    }

    /// The form kept in the keychain.
    public var stored: String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = .sortedKeys
        return String(decoding: (try? encoder.encode(self)) ?? Data(), as: UTF8.self)
    }

    public init?(stored: String) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let token = try? decoder.decode(GitHubToken.self, from: Data(stored.utf8)) else { return nil }
        self = token
    }
}

/// Signs in to the GitHub App with the device flow: the person enters a short
/// code on github.com, and the app gets a token. No client secret needed.
public struct GitHubSignIn {
    public struct Code: Equatable {
        public var deviceCode: String
        /// What the person types, such as `WDJB-MJHT`.
        public var userCode: String
        /// Where they type it.
        public var verificationURL: String
        /// Seconds between polls.
        public var interval: Int
        public var expires: Date
    }

    public enum Poll: Equatable {
        case waiting(interval: Int)
        case signedIn(GitHubToken)
    }

    public enum Failure: DescribedError, Equatable {
        case notConfigured
        case expired
        case denied
        case refused(String)

        public var description: String {
            switch self {
            case .notConfigured: return "this build of Ledgerdemain has no GitHub App to sign in to"
            case .expired: return "the code expired before it was entered. Start again"
            case .denied: return "the sign-in was canceled on GitHub"
            case .refused(let why): return "GitHub refused the sign-in: \(why)"
            }
        }
    }

    private let clientID: String
    private let send: Send
    private let now: () -> Date

    public init(clientID: String = GitHubApp.clientID, send: @escaping Send = HTTP.send, now: @escaping () -> Date = Date.init) {
        self.clientID = clientID
        self.send = send
        self.now = now
    }

    /// Asks GitHub for a code to show the person.
    public func start() throws -> Code {
        guard !clientID.isEmpty else { throw Failure.notConfigured }
        let answer: CodeAnswer = try post("https://github.com/login/device/code", [("client_id", clientID)])
        return Code(deviceCode: answer.device_code, userCode: answer.user_code, verificationURL: answer.verification_uri,
                    interval: max(answer.interval ?? 5, 1), expires: now().addingTimeInterval(TimeInterval(answer.expires_in ?? 900)))
    }

    /// Asks once whether the person has entered the code. Call it no more
    /// often than the interval it returns.
    public func poll(_ code: Code, interval: Int) throws -> Poll {
        let answer: TokenAnswer = try post("https://github.com/login/oauth/access_token", [
            ("client_id", clientID), ("device_code", code.deviceCode),
            ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
        ])
        switch answer.error {
        case nil: return .signedIn(try token(answer))
        case "authorization_pending": return .waiting(interval: interval)
        case "slow_down": return .waiting(interval: answer.interval ?? interval + 5)
        case "expired_token": throw Failure.expired
        case "access_denied": throw Failure.denied
        case let error?: throw Failure.refused(answer.error_description ?? error)
        }
    }

    /// Renews an expiring token. The old refresh token stops working, so the
    /// new token must be stored.
    public func refresh(_ old: GitHubToken) throws -> GitHubToken {
        guard let refresh = old.refresh else { return old }
        let answer: TokenAnswer = try post("https://github.com/login/oauth/access_token", [
            ("client_id", clientID), ("grant_type", "refresh_token"), ("refresh_token", refresh),
        ])
        if answer.error != nil { throw SourceError.unauthorized("github.com") }
        return try token(answer)
    }

    private func token(_ answer: TokenAnswer) throws -> GitHubToken {
        guard let access = answer.access_token else { throw Failure.refused("no token in the answer") }
        return GitHubToken(access: access, refresh: answer.refresh_token,
                           expires: answer.expires_in.map { now().addingTimeInterval(TimeInterval($0)) })
    }

    private func post<T: Decodable>(_ url: String, _ query: [(String, String)]) throws -> T {
        let (status, body) = try send(try HTTP.request(url, query: query, method: "POST", headers: ["Accept": "application/json"]))
        guard status == 200 else { throw SourceError.status("github.com", status) }
        return try HTTP.decode(body, from: "github.com")
    }

    struct CodeAnswer: Decodable {
        var device_code: String
        var user_code: String
        var verification_uri: String
        var expires_in: Int?
        var interval: Int?
    }

    struct TokenAnswer: Decodable {
        var access_token: String?
        var refresh_token: String?
        var expires_in: Int?
        var interval: Int?
        var error: String?
        var error_description: String?
    }
}
