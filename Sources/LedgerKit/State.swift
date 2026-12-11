import Foundation

/// The outcome of the last sync, kept for `ledgerdemain status`.
public struct SyncRecord: Codable, Equatable {
    public var date: Date
    /// Nil when the sync succeeded.
    public var error: String?
    public var changes: Int
    public var ledgers: Int

    public init(date: Date, error: String? = nil, changes: Int = 0, ledgers: Int = 0) {
        self.date = date
        self.error = error
        self.changes = changes
        self.ledgers = ledgers
    }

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
