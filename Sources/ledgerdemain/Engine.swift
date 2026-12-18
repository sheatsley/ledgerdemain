// Reading issues and running a sync, shared by the CLI and the menu bar app.
import Foundation
import LedgerKit

/// Where the settings and the last-sync record live.
struct Paths {
    /// A config file given with --config, which must exist.
    var explicitConfig: String?
    var config: String { explicitConfig ?? Config.defaultPath() }
    var state: String { SyncRecord.defaultPath() }

    func loadConfig() throws -> Config {
        try Config.load(path: config, required: explicitConfig != nil)
    }
}

/// A required setting that the config file doesn't have.
struct MissingSetting: DescribedError {
    var example: String
    var path: String
    var description: String { "a setting is missing. Add \(example) to \(path)" }
}

extension Config {
    /// The server and label, which have no defaults.
    func required(_ paths: Paths) throws -> (server: String, label: String) {
        guard let server else { throw MissingSetting(example: "server = \"https://gitea.example.com\"", path: paths.config) }
        guard let label else { throw MissingSetting(example: "label = \"waiting-on-me\"", path: paths.config) }
        return (server, label)
    }
}

/// The client for the configured server, with its token.
func makeClient(_ config: Config, _ paths: Paths, _ tokens: TokenStore) throws -> GiteaClient {
    let (server, label) = try config.required(paths)
    return GiteaClient(server: server, label: label, token: try tokens.token(for: server))
}

/// The waiting issues, without those in excluded repos.
func loadIssues(_ client: GiteaClient, _ config: Config) throws -> [GiteaIssue] {
    try client.waitingIssues().filter { !isExcluded($0.ref, config.exclude) }
}

#if canImport(EventKit)
/// One sync: reads the issues, plans the changes, and applies them unless
/// `dryRun`. Each change goes to `say`, each warning to `warn`. Saves the
/// outcome for `status` and the menu (not for a dry run) and returns it.
@discardableResult
func runSync(_ paths: Paths, tokens: TokenStore, dryRun: Bool, say: (String) -> Void, warn: (String) -> Void) -> SyncRecord {
    var summary = SyncRecord.load(path: paths.state)?.summary
    func finish(changes: Int = 0, error: String? = nil) -> SyncRecord {
        let record = SyncRecord(date: Date(), error: error, changes: changes, summary: summary)
        guard !dryRun else { return record }
        do { try record.save(path: paths.state) } catch { warn("can't save sync state: \(error.localizedDescription)") }
        return record
    }
    do {
        let config = try paths.loadConfig()
        let client = try makeClient(config, paths, tokens)
        let issues = try loadIssues(client, config)
        summary = Summary(issues)

        let store = RemindersStore()
        try store.requestAccess()
        let existing = store.managedReminders()
        var ended = Set<IssueRef>()
        for ref in issuesToLookUp(on: client.name, waiting: issues, existing: existing, exclude: config.exclude) {
            switch try client.lookUp(ref) {
            case .ended: ended.insert(ref)
            case .missing: warn("\(ref.key): can't find this issue any more; its reminder is left as it is")
            case .waiting: break
            }
        }

        let desired = issues.map { DesiredReminder($0, label: client.label, list: config.list) }
        let actions = planSync(desired: desired, existing: existing, ended: ended)
        let verb = dryRun ? "would " : ""
        for action in actions {
            switch action {
            case .create(let want): say("\(verb)create \(want.key): \(want.title)")
            case .update(_, let want): say("\(verb)update \(want.key): \(want.title)")
            case .reopen(_, let want): say("\(verb)reopen \(want.key): \(want.title)")
            case .complete(_, let key, let title, _): say("\(verb)complete \(key): \(title)")
            }
        }
        if !dryRun && !actions.isEmpty { try store.apply(actions) }
        return finish(changes: actions.count)
    } catch {
        // A refused token may have been replaced since it was read
        if error as? GiteaError == .unauthorized { tokens.forget() }
        return finish(error: error.localizedDescription)
    }
}
#endif
