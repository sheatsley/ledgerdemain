import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// An error whose description is written for people. `localizedDescription`
/// gives the same text, as it does for system errors.
public protocol DescribedError: LocalizedError, CustomStringConvertible {}

extension DescribedError {
    public var errorDescription: String? { description }
}

/// Why Gitea could not be read.
public enum GiteaError: DescribedError, Equatable {
    case unauthorized
    case forbidden
    case status(Int)
    case unreadable(String)
    case tooManyPages

    public var description: String {
        switch self {
        case .unauthorized: return "Gitea refused the token. Store a new one with: ledgerdemain token"
        case .forbidden: return "the token may not read issues. It needs the permission issue: Read"
        case .status(let code): return "Gitea answered with HTTP status \(code)"
        case .unreadable(let why): return "can't read Gitea's answer: \(why)"
        case .tooManyPages: return "Gitea returned more issues than expected"
        }
    }
}

/// What a single lookup says about an issue that the search didn't return.
public enum IssueLookup: Equatable {
    /// Open and still labeled.
    case waiting
    /// Closed, no longer labeled, or moved to another repo name (where the
    /// search finds it under its new key).
    case ended
    /// Not found: deleted, or the token can't see its repo any more.
    case missing
}

/// Reads issues from a Gitea server. Only ever sends GET requests.
public struct GiteaClient {
    /// Sends a request and returns the status code and body. Must not
    /// follow redirects.
    public typealias Send = (URLRequest) throws -> (status: Int, body: Data)

    /// The server as reminder keys name it, without `https://`.
    public let name: String
    public let label: String
    private let api: String
    private let token: String
    private let send: Send
    private static let maxPages = 100

    /// `server` is the address from the settings, such as
    /// `https://gitea.example.com`, and `label` the one that marks an issue
    /// as waiting.
    public init(server: String, label: String, token: String, send: @escaping Send = GiteaClient.sendWithURLSession) {
        name = server.hasPrefix("https://") ? String(server.dropFirst(8)) : server
        self.label = label
        api = server + "/api/v1"
        self.token = token
        self.send = send
    }

    /// Every open issue with the label, in every repo the
    /// token can see, sorted by repo and number. Pull requests are left out.
    public func waitingIssues() throws -> [GiteaIssue] {
        var found: [IssueRef: GiteaIssue] = [:]
        for page in 1...Self.maxPages {
            let (status, body) = try get("/repos/issues/search", [
                ("type", "issues"), ("state", "open"), ("labels", label), ("limit", "50"), ("page", "\(page)"),
            ])
            try Self.check(status)
            let answers: [IssueAnswer] = try Self.decode(body)
            if answers.isEmpty {
                return found.values.sorted {
                    ($0.ref.repo, $0.ref.owner, $0.ref.number) < ($1.ref.repo, $1.ref.owner, $1.ref.number)
                }
            }
            // Gitea ignores a label that exists nowhere and returns every
            // issue, so check the label here too
            for issue in answers.map({ $0.issue(on: name) }) where issue.isWaiting(label: label) { found[issue.ref] = issue }
        }
        throw GiteaError.tooManyPages
    }

    /// Looks up one issue.
    public func lookUp(_ ref: IssueRef) throws -> IssueLookup {
        let (status, body) = try get("/repos/\(Self.escape(ref.owner))/\(Self.escape(ref.repo))/issues/\(ref.number)")
        switch status {
        case 301, 302, 307, 308: return .ended
        case 403, 404: return .missing
        default:
            try Self.check(status)
            let answer: IssueAnswer = try Self.decode(body)
            let issue = answer.issue(on: name)
            return issue.isWaiting(label: label) && issue.ref == ref ? .waiting : .ended
        }
    }

    private func get(_ path: String, _ query: [(String, String)] = []) throws -> (status: Int, body: Data) {
        let suffix = query.isEmpty ? "" : "?" + query.map { "\($0.0)=\(Self.escape($0.1))" }.joined(separator: "&")
        guard let url = URL(string: api + path + suffix) else { throw GiteaError.unreadable("bad address \(api + path)") }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try send(request)
    }

    private static func check(_ status: Int) throws {
        switch status {
        case 200: return
        case 401: throw GiteaError.unauthorized
        case 403: throw GiteaError.forbidden
        default: throw GiteaError.status(status)
        }
    }

    private static func decode<T: Decodable>(_ body: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: body)
        } catch {
            throw GiteaError.unreadable("\(error)")
        }
    }

    private static func escape(_ text: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    private static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)

    /// Sends a request with URLSession and waits for the answer. Redirects
    /// are not followed, so the token only goes to the configured server.
    public static func sendWithURLSession(_ request: URLRequest) throws -> (status: Int, body: Data) {
        let done = DispatchSemaphore(value: 0)
        var result: Result<(status: Int, body: Data), Error> = .failure(GiteaError.unreadable("no answer"))
        let task = session.dataTask(with: request) { data, response, error in
            if let error {
                result = .failure(error)
            } else if let http = response as? HTTPURLResponse {
                result = .success((http.statusCode, data ?? Data()))
            }
            done.signal()
        }
        task.resume()
        done.wait()
        return try result.get()
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
