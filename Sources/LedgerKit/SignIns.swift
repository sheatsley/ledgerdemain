import Foundation

/// Where sign-ins are kept: the login keychain, or a stand-in in tests.
public protocol SignInKeychain {
    /// Stores a server's sign-in, replacing an older one.
    func save(_ signIn: String, for server: String) throws
    /// Removes a server's sign-in, if there is one.
    func delete(for server: String) throws
}

public enum SignInError: DescribedError, Equatable {
    case notRemoved(server: String, reason: String)
    case notSetUp(server: String)

    public var description: String {
        switch self {
        case .notRemoved(let server, let reason):
            return "couldn't remove the sign-in for \(server) from the keychain, so nothing was changed: \(reason)"
        case .notSetUp(let server):
            return "\(server) is no longer set up, so its renewed sign-in wasn't stored"
        }
    }
}

/// Changes the config file and the keychain together, so that a sign-in is
/// stored only for a server that is set up. Every change in this process takes
/// one lock, since the settings window and a sync run on different threads.
public struct SignIns {
    private static let lock = NSLock()

    private let path: String
    private let keychain: SignInKeychain

    /// `path` is the config file's.
    public init(path: String, keychain: SignInKeychain) {
        self.path = path
        self.keychain = keychain
    }

    /// Adds `source` to the config, or puts it in place of `old`, and stores
    /// its sign-in; nil leaves the stored one. When the server changes, the
    /// old server's sign-in goes. If a step fails, the earlier ones are
    /// undone. Returns the new config.
    public func save(_ source: Source, replacing old: Source? = nil, signIn: String?, in config: Config) throws -> Config {
        if let old { try source.checkMove(from: old) }
        return try Self.lock.withLock {
            var changed = config
            if let old, let index = changed.sources.firstIndex(where: { $0.server == old.server }) {
                changed.sources[index] = source
            } else {
                changed.sources.append(source)
            }
            let isNewServer = old?.server != source.server
            if let signIn { try keychain.save(signIn, for: source.server) }
            do {
                try changed.save(path: path)
                if let old, isNewServer {
                    do { try delete(old.server) } catch {
                        try? config.save(path: path)
                        throw error
                    }
                }
            } catch {
                if isNewServer { try? keychain.delete(for: source.server) }
                throw error
            }
            return changed
        }
    }

    /// Removes the source and its sign-in. If the keychain refuses, the source
    /// stays, so that it can be removed again. Returns the new config.
    public func remove(_ source: Source, from config: Config) throws -> Config {
        try Self.lock.withLock {
            try delete(source.server)
            var changed = config
            changed.sources.removeAll { $0.server == source.server }
            try changed.save(path: path)
            return changed
        }
    }

    /// Stores a sign-in that was renewed in the background, unless its server
    /// was removed meanwhile. A config that can't be read doesn't count as
    /// removed: the old sign-in no longer works, so the new one must be kept.
    public func storeRenewed(_ signIn: String, for server: String) throws {
        try Self.lock.withLock {
            if let config = try? Config.load(path: path), !config.sources.contains(where: { $0.server == server }) {
                throw SignInError.notSetUp(server: server)
            }
            try keychain.save(signIn, for: server)
        }
    }

    private func delete(_ server: String) throws {
        do { try keychain.delete(for: server) } catch {
            throw SignInError.notRemoved(server: server, reason: error.localizedDescription)
        }
    }
}

extension Source {
    /// Whether this source can go on using the sign-in stored for `old`: a
    /// sign-in belongs to one server.
    public func keepsSignIn(of old: Source) -> Bool { service == old.service && server == old.server }

    /// Owner names mean something on one server only, so a source that has
    /// them doesn't move to another.
    public func checkMove(from old: Source) throws {
        if !old.owners.isEmpty && server != old.server { throw OwnersStay(server: old.name) }
    }

    public struct OwnersStay: DescribedError, Equatable {
        var server: String
        public var description: String {
            "This source reads only the owners set for \(server), and the same names can be other people on another server. Remove it, add the new server with its own owners to the settings file, then open the settings again and choose Edit to paste its token"
        }
    }
}

/// The token for `server` where there is no keychain: `$LEDGERDEMAIN_TOKEN`,
/// if `$LEDGERDEMAIN_SERVER` names this server.
public func environmentToken(for server: String,
                             environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
    guard let token = environment["LEDGERDEMAIN_TOKEN"], !token.isEmpty,
          let named = environment["LEDGERDEMAIN_SERVER"], (try? Source.checkServer(named)) == server else { return nil }
    return token
}
