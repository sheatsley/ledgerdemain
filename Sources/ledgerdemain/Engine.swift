// Loading ledgers and running a sync, shared by the CLI and the menu bar app.
import Foundation
import LedgerKit

/// Where the settings and the last-sync record live.
struct Paths {
    /// A config file given with --config, which must exist.
    var explicitConfig: String?
    var config: String { explicitConfig ?? Config.defaultPath() }
    var state: String { SyncRecord.defaultPath() }
}

/// Reads the config and every ledger, passing each warning to `warn`.
func loadAll(_ paths: Paths, warn: (String) -> Void = { _ in }) throws -> (Config, Scan, [LoadedLedger]) {
    let config = try Config.load(path: paths.config, required: paths.explicitConfig != nil)
    let scan = scanLedgers(config)
    let loaded = scan.sources.map { loadLedger($0, list: config.list) }
    for warning in scan.warnings { warn(warning) }
    for ledger in loaded {
        for warning in ledger.warnings { warn("\(ledger.source.name): \(warning)") }
    }
    return (config, scan, loaded)
}

#if canImport(EventKit)
/// One sync: loads the ledgers, plans the changes, and applies them unless
/// `dryRun`. Each change goes to `say`, each warning to `warn`. Saves the
/// outcome for `status` and the menu (not for a dry run) and returns it.
@discardableResult
func runSync(_ paths: Paths, dryRun: Bool, say: (String) -> Void, warn: (String) -> Void) -> SyncRecord {
    func finish(_ record: SyncRecord) -> SyncRecord {
        guard !dryRun else { return record }
        do { try record.save(path: paths.state) } catch { warn("can't save sync state: \(error.localizedDescription)") }
        return record
    }
    let loaded: [LoadedLedger]
    do {
        (_, _, loaded) = try loadAll(paths, warn: warn)
    } catch {
        return finish(SyncRecord(date: Date(), error: "\(error)"))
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
            case .create(let want): say("\(verb)create \(want.key): \(want.title)")
            case .update(_, let want): say("\(verb)update \(want.key): \(want.title)")
            case .complete(_, let key, let title): say("\(verb)complete \(key): \(title)")
            }
        }
        if !dryRun && !actions.isEmpty { try store.apply(actions) }
        return finish(SyncRecord(date: Date(), changes: actions.count, ledgers: loaded.count))
    } catch {
        return finish(SyncRecord(date: Date(), error: "\(error)"))
    }
}
#endif
