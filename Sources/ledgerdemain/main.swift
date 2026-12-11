import Foundation
import LedgerKit

let version = "0.1.0"

let usage = """
usage: ledgerdemain <command> [--config PATH]

Keeps the items under "## Waiting on Ryan" in your repos' ledger.md files in
a Reminders list.

commands:
  status          show the version, settings, last sync and each ledger's state
  show            print every open item and any warnings
  sync            update Reminders to match the ledgers
  sync --dry-run  print what sync would change, without changing anything
  watch           sync now, whenever a ledger changes, and every 15 minutes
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

func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

// Line-buffer output so the service log stays current
setvbuf(stdout, nil, _IOLBF, 0)

// Arguments
var args = Array(CommandLine.arguments.dropFirst())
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
        print("ledgerdemain \(version)")
        exit(0)
    case "--config":
        guard !args.isEmpty else { fail("--config needs a path", code: 2) }
        configArg = args.removeFirst()
    case "--dry-run", "-n":
        dryRun = true
    case "status", "show", "sync", "watch":
        guard command == nil else { fail("one command at a time\n\(usage)", code: 2) }
        command = arg
    default:
        fail("unknown argument \(arg)\n\(usage)", code: 2)
    }
}
guard let command else { fail("no command\n\(usage)", code: 2) }
if dryRun && command != "sync" { fail("--dry-run goes with sync", code: 2) }

// Constants from here on, so the sync functions can run on any queue
let configPath = configArg
let resolvedConfigPath = configPath ?? Config.defaultPath()
let statePath = SyncRecord.defaultPath()

/// Reads the config (an explicit --config must exist) and every ledger.
@Sendable func loadAll(reportWarnings: Bool) throws -> (Config, Scan, [LoadedLedger]) {
    let config = try Config.load(path: resolvedConfigPath, required: configPath != nil)
    let scan = scanLedgers(config)
    let loaded = scan.sources.map { loadLedger($0, list: config.list) }
    if reportWarnings {
        for warning in scan.warnings { warn(warning) }
        for ledger in loaded {
            for warning in ledger.warnings { warn("\(ledger.source.name): \(warning)") }
        }
    }
    return (config, scan, loaded)
}

/// One sync. Records the outcome for `status` unless it is a dry run.
/// Returns false on failure.
@discardableResult
@Sendable func runSync(dryRun: Bool) -> Bool {
    #if canImport(EventKit)
    func record(_ r: SyncRecord) {
        guard !dryRun else { return }
        do { try r.save(path: statePath) } catch { warn("can't save sync state: \(error.localizedDescription)") }
    }
    let loaded: [LoadedLedger]
    do {
        (_, _, loaded) = try loadAll(reportWarnings: true)
    } catch {
        FileHandle.standardError.write(Data("ledgerdemain: \(error)\n".utf8))
        record(SyncRecord(date: Date(), error: "\(error)"))
        return false
    }
    let store = RemindersStore()
    do {
        try store.requestAccess()
        let existing = store.managedReminders()
        let synced = Set(loaded.filter(\.isSynced).map(\.source.name))
        let actions = planSync(desired: loaded.flatMap(\.reminders), existing: existing, syncedProjects: synced)
        let verb = dryRun ? "would " : ""
        for action in actions {
            switch action {
            case .create(let want): print("\(verb)create \(want.key): \(want.title)")
            case .update(_, let want): print("\(verb)update \(want.key): \(want.title)")
            case .complete(_, let key, let title): print("\(verb)complete \(key): \(title)")
            }
        }
        if !dryRun && !actions.isEmpty { try store.apply(actions) }
        print("\(localTime(Date())) \(dryRun ? "dry run: " : "")\(plural(actions.count, "change")), \(plural(loaded.count, "ledger"))")
        record(SyncRecord(date: Date(), changes: actions.count, ledgers: loaded.count))
        return true
    } catch {
        FileHandle.standardError.write(Data("ledgerdemain: \(error)\n".utf8))
        record(SyncRecord(date: Date(), error: "\(error)"))
        return false
    }
    #else
    fail("sync needs macOS (EventKit); use show or status to check ledgers here")
    #endif
}

switch command {
case "status":
    print("ledgerdemain \(version)")
    let config: Config, scan: Scan, loaded: [LoadedLedger]
    do {
        (config, scan, loaded) = try loadAll(reportWarnings: false)
    } catch {
        fail("\(error)")
    }
    let exists = FileManager.default.fileExists(atPath: resolvedConfigPath)
    print("config     \(resolvedConfigPath)\(exists ? "" : " (none; using defaults)")")
    print("scanning   \(config.roots.joined(separator: ", "))\(config.exclude.isEmpty ? "" : " (skipping \(config.exclude.joined(separator: ", ")))")")
    print("list       \(config.list)")
    #if canImport(EventKit)
    print("reminders  \(RemindersStore.accessDescription())")
    #endif
    if let last = SyncRecord.load(path: statePath) {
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

case "show":
    let loaded: [LoadedLedger]
    do {
        (_, _, loaded) = try loadAll(reportWarnings: true)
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

case "sync":
    exit(runSync(dryRun: dryRun) ? 0 : 1)

case "watch":
    #if canImport(EventKit) && canImport(CoreServices)
    let roots: [String]
    do {
        roots = try Config.load(path: resolvedConfigPath, required: configPath != nil).roots
    } catch {
        fail("\(error)")
    }
    // Every sync runs on this one queue, so syncs never overlap
    let queue = DispatchQueue(label: "ledgerdemain.sync")
    queue.async { runSync(dryRun: false) }
    let watcher = LedgerWatcher(roots: roots, queue: queue) {
        print("\(localTime(Date())) ledger changed")
        runSync(dryRun: false)
    }
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now() + 900, repeating: 900, leeway: .seconds(30))
    timer.setEventHandler { runSync(dryRun: false) }
    timer.resume()
    print("\(localTime(Date())) watching \(roots.joined(separator: ", "))")
    withExtendedLifetime((watcher, timer)) { dispatchMain() }
    #else
    fail("watch needs macOS")
    #endif

default:
    fail("unknown command \(command)", code: 2)
}
