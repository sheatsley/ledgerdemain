// The Gitea token: kept in the login keychain, and cached while the app runs.
import Foundation
import LedgerKit
#if canImport(Security)
import Security
#endif

enum TokenError: DescribedError {
    case notStored(server: String)
    case keychain(String)

    var description: String {
        switch self {
        case .notStored(let server):
            #if canImport(Security)
            return "no sign-in stored for \(server). Set it up in Ledgerdemain's settings"
            #else
            return "no token for \(server). Set LEDGERDEMAIN_TOKEN, and LEDGERDEMAIN_SERVER to the server it is for; the keychain needs macOS"
            #endif
        case .keychain(let message): return "can't use the keychain: \(message)"
        }
    }
}

/// The login keychain, for `SignIns`.
struct Keychain: SignInKeychain {
    func save(_ signIn: String, for server: String) throws { try TokenStore.save(signIn, for: server) }
    func delete(for server: String) throws { try TokenStore.delete(for: server) }
}

/// Finds the stored sign-in for a server (its https address). Not thread
/// safe: use one per queue.
final class TokenStore {
    static let service = "me.sheatsley.ledgerdemain"

    private var cached: [String: Result<String, Error>] = [:]

    /// The stored text, from the keychain the first time. A refusal is
    /// remembered too, so macOS doesn't ask again at every sync; `forget`
    /// clears it.
    func token(for server: String) throws -> String {
        if let cached = cached[server] { return try cached.get() }
        let result = Result { try Self.read(server) }
        if case .failure(TokenError.notStored) = result { return try result.get() }
        cached[server] = result
        return try result.get()
    }

    /// Remembers a value that was just stored.
    func remember(_ token: String, for server: String) { cached[server] = .success(token) }

    /// Makes the next `token(for:)` read the keychain again: for one server,
    /// or all.
    func forget(_ server: String? = nil) {
        if let server { cached[server] = nil } else { cached = [:] }
    }

    #if canImport(Security)
    private static func query(_ server: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: server]
    }

    private static func read(_ server: String) throws -> String {
        var query = query(server)
        query[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { throw TokenError.notStored(server: server) }
        guard status == errSecSuccess else { throw failure(status) }
        guard let data = item as? Data, let token = String(data: data, encoding: .utf8) else {
            throw TokenError.keychain("the stored token isn't text")
        }
        return token
    }

    /// Stores the token, replacing an older one. The item belongs to this
    /// executable, so macOS asks before anything else may read it, including
    /// the next version of ledgerdemain (it has no Developer ID signature).
    static func save(_ token: String, for server: String) throws {
        let deleted = SecItemDelete(query(server) as CFDictionary)
        guard deleted == errSecSuccess || deleted == errSecItemNotFound else { throw failure(deleted) }
        var item = query(server)
        item[kSecAttrLabel] = "Ledgerdemain sign-in for \(server)"
        item[kSecValueData] = Data(token.utf8)
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { throw failure(added) }
    }

    /// Removes a server's sign-in, if there is one.
    static func delete(for server: String) throws {
        let status = SecItemDelete(query(server) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status) }
    }

    private static func failure(_ status: OSStatus) -> TokenError {
        .keychain(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")
    }
    #else
    /// For development on Linux, which has no keychain.
    private static func read(_ server: String) throws -> String {
        guard let token = environmentToken(for: server) else { throw TokenError.notStored(server: server) }
        return token
    }

    static func save(_ token: String, for server: String) throws {
        throw TokenError.keychain("the keychain needs macOS")
    }

    static func delete(for server: String) throws {}
    #endif
}
