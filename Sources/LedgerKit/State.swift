import Foundation

/// The outcome of the last sync, kept for `ledgerdemain status` and the menu.
public struct SyncRecord: Codable, Equatable {
    public var date: Date
    /// Nil when the sync succeeded.
    public var error: String?
    public var changes: Int
    /// What was waiting at the last sync that could read Gitea.
    public var summary: Summary?

    public init(date: Date, error: String? = nil, changes: Int = 0, summary: Summary? = nil) {
        self.date = date
        self.error = error
        self.changes = changes
        self.summary = summary
    }

    /// What was waiting, for the log and `status`.
    public var outcome: String { summary.map { $0.headline.prefix(1).lowercased() + $0.headline.dropFirst() } ?? "issues not read" }

    /// `$XDG_STATE_HOME/ledgerdemain/last-sync.json`, else
    /// `~/.local/state/ledgerdemain/last-sync.json`.
    public static func defaultPath(environment: [String: String] = ProcessInfo.processInfo.environment,
                                   home: String = NSHomeDirectory()) -> String {
        let base = environment["XDG_STATE_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? home + "/.local/state"
        return base + "/ledgerdemain/last-sync.json"
    }

    public static func load(path: String) -> SyncRecord? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SyncRecord.self, from: data)
    }

    public func save(path: String) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try encoder.encode(self).write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
