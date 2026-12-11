import Foundation

/// The ledgers found under the config's roots.
public struct Scan {
    public var sources: [LedgerSource]
    public var warnings: [String]
}

/// Finds `<root>/<repo>/ledger.md` for every repo folder in every root,
/// skipping hidden and excluded folders. Folders without a ledger are
/// ignored. When two roots hold a repo of the same name, the first wins.
public func scanLedgers(_ config: Config) -> Scan {
    let fm = FileManager.default
    var sources: [LedgerSource] = []
    var warnings: [String] = []
    for root in config.roots {
        guard let names = try? fm.contentsOfDirectory(atPath: root) else {
            warnings.append("can't read folder \(root)")
            continue
        }
        for name in names.sorted() where !name.hasPrefix(".") && !config.exclude.contains(name) {
            var isDir: ObjCBool = false
            let dir = root + "/" + name
            guard fm.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue else { continue }
            let path = dir + "/ledger.md"
            guard fm.fileExists(atPath: path) else { continue }
            if let other = sources.first(where: { $0.name == name }) {
                warnings.append("\(path) skipped: \(other.path) has the same repo name")
                continue
            }
            sources.append(LedgerSource(path: path, name: name))
        }
    }
    return Scan(sources: sources, warnings: warnings)
}

/// One ledger after reading and parsing it.
public struct LoadedLedger {
    public var source: LedgerSource
    /// Nil when the file could not be read.
    public var ledger: Ledger?
    public var reminders: [DesiredReminder]
    /// Problems to report, including why the ledger was skipped.
    public var warnings: [String]

    /// True when the ledger was read and has the section, so its items
    /// are authoritative: reminders for items it no longer lists are
    /// completed.
    public var isSynced: Bool { ledger?.hasSection == true }
}

public func loadLedger(_ source: LedgerSource, list: String) -> LoadedLedger {
    let text: String
    do {
        text = try String(contentsOfFile: source.path, encoding: .utf8)
    } catch {
        return LoadedLedger(source: source, ledger: nil, reminders: [],
                            warnings: ["can't read ledger: \(error.localizedDescription); skipped"])
    }
    let ledger = Ledger.parse(text)
    var warnings = ledger.warnings
    if !ledger.hasSection { warnings[0] += "; skipped" }
    let (reminders, more) = desiredReminders(for: ledger, project: source.name, list: list)
    warnings += more
    return LoadedLedger(source: source, ledger: ledger, reminders: reminders, warnings: warnings)
}
