// The command-line interface: status, show and sync.
import Foundation
import LedgerKit

let usage = """
usage: ledgerdemain <command> [--config PATH]

Keeps the items under "## Waiting on Ryan" in your repos' ledger.md files in
a Reminders list. The Ledgerdemain menu bar app syncs in the background; these
commands check ledgers and sync by hand.

commands:
  status          show the version, settings, last sync and each ledger's state
  show            print every open item and any warnings
  sync            update Reminders to match the ledgers
  sync --dry-run  print what sync would change, without changing anything
  --version       print the version

Settings come from \(Config.defaultPath()) (or $LEDGERDEMAIN_CONFIG)
if it exists. Without it, ledgerdemain scans ~/repos/*/ledger.md and uses
the list "\(Config.defaultList)".
"""

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data("ledgerdemain: \(message)\n".utf8))
    exit(code)
}

func warn(_ message: String) {
    FileHandle.standardError.write(Data("warning: \(message)\n".utf8))
}

func localTime(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
    return formatter.string(from: date)
}

/// Runs one command and exits.
func runCLI(_ arguments: [String]) -> Never {
    var args = arguments
    var configArg: String?
    var dryRun = false
    var command: String?
    while !args.isEmpty {
        let arg = args.removeFirst()
        switch arg {
        case "-h", "--help", "help":
            print(usage)
            exit(0)
        case "--version":
            print("ledgerdemain \(AppInfo.current.version)")
            exit(0)
        case "--config":
            guard !args.isEmpty else { fail("--config needs a path", code: 2) }
            configArg = args.removeFirst()
        case "--dry-run", "-n":
            dryRun = true
        case "status", "show", "sync":
            guard command == nil else { fail("one command at a time\n\(usage)", code: 2) }
            command = arg
        default:
            fail("unknown argument \(arg)\n\(usage)", code: 2)
        }
    }
    guard let command else { fail("no command\n\(usage)", code: 2) }
    if dryRun && command != "sync" { fail("--dry-run goes with sync", code: 2) }
    let paths = Paths(explicitConfig: configArg)

    switch command {
    case "status":
        status(paths)
    case "show":
        show(paths)
    default:
        #if canImport(EventKit)
        let record = runSync(paths, dryRun: dryRun, say: { print($0) }, warn: warn)
        if let error = record.error { fail(error) }
        print("\(localTime(record.date)) \(dryRun ? "dry run: " : "")\(plural(record.changes, "change")), \(plural(record.ledgers, "ledger"))")
        #else
        fail("sync needs macOS (EventKit); use show or status to check ledgers here")
        #endif
    }
    exit(0)
}

private func status(_ paths: Paths) {
    print("ledgerdemain \(AppInfo.current.version)")
    let config: Config, scan: Scan, loaded: [LoadedLedger]
    do {
        (config, scan, loaded) = try loadAll(paths)
    } catch {
        fail("\(error)")
    }
    let exists = FileManager.default.fileExists(atPath: paths.config)
    print("config     \(paths.config)\(exists ? "" : " (none; using defaults)")")
    print("scanning   \(config.roots.joined(separator: ", "))\(config.exclude.isEmpty ? "" : " (skipping \(config.exclude.joined(separator: ", ")))")")
    print("list       \(config.list)")
    #if canImport(EventKit)
    print("reminders  \(RemindersStore.accessDescription())")
    #endif
    if let last = SyncRecord.load(path: paths.state) {
        let outcome = last.error.map { "failed: \($0)" } ?? "\(plural(last.changes, "change")), \(plural(last.ledgers, "ledger"))"
        print("last sync  \(localTime(last.date)): \(outcome)")
    } else {
        print("last sync  never")
    }
    print("ledgers    \(loaded.count) found")
    let width = loaded.map(\.source.name.count).max() ?? 0
    for entry in loaded {
        let name = entry.source.name.padding(toLength: width, withPad: " ", startingAt: 0)
        let state: String
        if let ledger = entry.ledger, ledger.hasSection {
            state = plural(ledger.openItems.count, "open item")
        } else {
            state = entry.warnings.first ?? "skipped"
        }
        let extra = entry.isSynced && !entry.warnings.isEmpty ? " (\(plural(entry.warnings.count, "warning")); see show)" : ""
        print("  \(name)  \(state)\(extra)")
    }
    for warning in scan.warnings { print("warning: \(warning)") }
}

private func show(_ paths: Paths) {
    let loaded: [LoadedLedger]
    do {
        (_, _, loaded) = try loadAll(paths, warn: warn)
    } catch {
        fail("\(error)")
    }
    if loaded.isEmpty { print("no ledgers found") }
    for (index, entry) in loaded.enumerated() {
        if index > 0 { print("") }
        print("\(entry.source.name) (\(entry.source.path))")
        guard let ledger = entry.ledger, ledger.hasSection else {
            print("  skipped")
            continue
        }
        if ledger.openItems.isEmpty { print("  nothing waiting") }
        for item in ledger.openItems {
            let kind = item.kind.map { "[\($0)] " } ?? ""
            let id = item.id.map { "\($0) " } ?? ""
            print("  - \(kind)\(id)\(item.title)")
            for line in item.notes.split(separator: "\n", omittingEmptySubsequences: false) where !item.notes.isEmpty {
                print("      \(line)")
            }
        }
    }
}
