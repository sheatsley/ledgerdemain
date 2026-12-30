import Foundation

/// Which accounts the `owners` of the Gitea sources are, by the ID each server
/// gave when an owner was first read. A name can pass to somebody else when
/// its account is renamed or deleted; an ID can't.
public struct OwnerAccounts {
    public var path: String

    public init(path: String = OwnerAccounts.defaultPath()) { self.path = path }

    /// `$XDG_STATE_HOME/ledgerdemain/owners.json`, else
    /// `~/.local/state/ledgerdemain/owners.json`.
    public static func defaultPath(environment: [String: String] = ProcessInfo.processInfo.environment,
                                   home: String = NSHomeDirectory()) -> String {
        let folder = (SyncRecord.defaultPath(environment: environment, home: home) as NSString).deletingLastPathComponent
        return folder + "/owners.json"
    }

    public struct Unreadable: DescribedError {
        var path: String
        public var description: String { "can't read which accounts the owners are from \(path). Delete that file to start over with the accounts that have the names now" }
    }

    /// Checks that the owners of a server's source are still the accounts they
    /// were, and remembers new ones. Owners that aren't in `found` are
    /// forgotten, so removing one from the settings and adding it again
    /// accepts the account that has the name now.
    public func check(_ found: [(owner: String, id: Int)], on server: String) throws {
        var all: [String: [String: Int]] = [:]
        if FileManager.default.fileExists(atPath: path) {
            guard let data = FileManager.default.contents(atPath: path),
                  let saved = try? JSONDecoder().decode([String: [String: Int]].self, from: data) else { throw Unreadable(path: path) }
            all = saved
        }
        let known = all[server] ?? [:]
        var now: [String: Int] = [:]
        for (owner, id) in found {
            let name = owner.lowercased()
            if let old = known[name], old != id { throw SourceError.ownerChanged(server, owner) }
            now[name] = id
        }
        guard now != known else { return }
        all[server] = now.isEmpty ? nil : now
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try encoder.encode(all).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
