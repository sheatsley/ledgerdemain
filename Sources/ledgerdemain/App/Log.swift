#if canImport(AppKit)
// Simple file logging for the menu bar app, so problems can be diagnosed later.
import Foundation

/// Appends timestamped lines to ~/Library/Logs/Ledgerdemain/ledgerdemain.log
/// (Console.app lists it under Log Reports) and to the system log. At launch,
/// a file over about 1 MB is moved to ledgerdemain.log.1, replacing the older one.
enum Log {
    static let fileURL: URL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logs/Ledgerdemain/ledgerdemain.log")

    private static let maxSize = 1_000_000
    private static let lock = NSLock()

    /// Formats timestamps as "2026-12-11 13:53:02.123" in local time.
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    /// Creates the folder and rotates an oversized file. Call once at launch.
    static func start() {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let size = (try? fileManager.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? 0
        if size > maxSize {
            let older = fileURL.appendingPathExtension("1")
            try? fileManager.removeItem(at: older)
            try? fileManager.moveItem(at: fileURL, to: older)
        }
    }

    /// Writes one line, such as "2026-12-11 13:53:02.123 [sync] 2 changes".
    /// Safe to call from any thread.
    static func write(_ category: String, _ message: String) {
        NSLog("Ledgerdemain [%@] %@", category, message)
        lock.lock()
        defer { lock.unlock() }
        let line = "\(formatter.string(from: Date())) [\(category)] \(message)\n"
        let data = Data(line.utf8)
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: fileURL)
        }
    }
}
#endif
