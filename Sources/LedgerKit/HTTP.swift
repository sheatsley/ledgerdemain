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

/// Why a server could not be read.
public enum SourceError: DescribedError, Equatable {
    /// The token was refused: it was revoked, expired or mistyped.
    case unauthorized(String)
    /// The token may not read issues.
    case forbidden(String)
    case status(String, Int)
    case unreadable(String, String)
    case tooManyPages(String)
    /// The server has no user or organization with this name.
    case unknownOwner(String, String)
    /// The token may not read users.
    case needsUserPermission(String)
    /// The name of an owner belongs to another account than before.
    case ownerChanged(String, String)

    public var description: String {
        switch self {
        case .unauthorized(let server): return "\(server) refused the sign-in. Set it up again in Ledgerdemain's settings"
        case .forbidden(let server): return "\(server) doesn't let this sign-in read issues"
        case .status(let server, let code): return "\(server) answered with HTTP status \(code)"
        case .unreadable(let server, let why): return "can't read the answer from \(server): \(why)"
        case .tooManyPages(let server): return "\(server) returned more issues than expected"
        case .unknownOwner(let server, let owner): return "\(server) has no user or organization named \(owner). Check owners in the settings file"
        case .needsUserPermission(let server): return "\(server) doesn't let this token read users. Make a token with issue: Read and user: Read, and set it in Ledgerdemain's settings"
        case .ownerChanged(let server, let owner): return "\(owner) on \(server) is another account than before, so its issues aren't read. If that is right, remove \(owner) from owners in the settings file, sync, and add it again"
        }
    }
}

/// Sends a request and returns the status code and body. Must not follow
/// redirects.
public typealias Send = (URLRequest) throws -> (status: Int, body: Data)

public enum HTTP {
    static func request(_ url: String, query: [(String, String)] = [], method: String = "GET",
                        headers: [String: String]) throws -> URLRequest {
        let suffix = query.isEmpty ? "" : "?" + query.map { "\($0.0)=\(escape($0.1))" }.joined(separator: "&")
        guard let address = URL(string: url + suffix) else { throw SourceError.unreadable(url, "bad address") }
        var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = method
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        return request
    }

    static func decode<T: Decodable>(_ body: Data, from server: String) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: body)
        } catch {
            throw SourceError.unreadable(server, "\(error)")
        }
    }

    /// Escapes a path segment or query value.
    static func escape(_ text: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    private static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)

    /// Sends a request with URLSession and waits for the answer. Redirects
    /// are not followed, so a token only goes where it was sent.
    public static func send(_ request: URLRequest) throws -> (status: Int, body: Data) {
        let done = DispatchSemaphore(value: 0)
        let box = ResultBox()
        let task = session.dataTask(with: request) { data, response, error in
            if let error {
                box.result = .failure(error)
            } else if let http = response as? HTTPURLResponse {
                box.result = .success((http.statusCode, data ?? Data()))
            }
            done.signal()
        }
        task.resume()
        done.wait()
        return try box.result.get()
    }

    private final class ResultBox: @unchecked Sendable {
        var result: Result<(status: Int, body: Data), Error> = .failure(SourceError.unreadable("the server", "no answer"))
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
