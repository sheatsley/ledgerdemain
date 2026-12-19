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

struct NoSources: DescribedError {
    var description: String { "nothing is set up to read issues from. Add a source in Ledgerdemain's settings" }
}

/// Makes clients from the stored sign-ins, renewing GitHub's when they are
/// about to expire. Not thread safe: use one per queue.
final class Credentials {
    let tokens = TokenStore()

    func client(for source: Source) throws -> IssueSource {
        let stored = try tokens.token(for: source.server)
        switch source.service {
        case .gitea:
            return GiteaClient(server: source.server, label: source.label, token: stored)
        case .github:
            guard var token = GitHubToken(stored: stored) else {
                throw TokenError.keychain("the stored GitHub sign-in can't be read. Sign in again in Ledgerdemain's settings")
            }
            if token.needsRefresh() { token = try renew(token, for: source.server) }
            return GitHubClient(label: source.label, token: token.access)
        }
    }

    /// Renews a GitHub token and stores the new one. If that fails, another
    /// copy of Ledgerdemain (the app or the command) may have renewed it
    /// first, which retires the old refresh token: use what it stored.
    private func renew(_ token: GitHubToken, for server: String) throws -> GitHubToken {
        do {
            let renewed = try GitHubSignIn().refresh(token)
            try tokens.replace(renewed.stored, for: server)
            return renewed
        } catch {
            tokens.forget(server)
            if let stored = try? tokens.token(for: server), let other = GitHubToken(stored: stored),
               other != token, !other.needsRefresh() {
                return other
            }
            throw error
        }
    }

    /// Reads the keychain again next time, after a refusal or a new sign-in.
    func forget(_ server: String? = nil) { tokens.forget(server) }
}

/// What one source gave.
struct SourceRead {
    var source: Source
    var client: IssueSource?
    var issues: [RemoteIssue] = []
    var error: Error?
}

/// Reads every source's waiting issues, without those in excluded repos.
/// A source that fails doesn't stop the others.
func readSources(_ config: Config, _ credentials: Credentials) throws -> [SourceRead] {
    if config.sources.isEmpty { throw NoSources() }
    return config.sources.map { source in
        do {
            let client = try credentials.client(for: source)
            let issues = try client.waitingIssues().filter { !isExcluded($0.ref, source.exclude) }
            return SourceRead(source: source, client: client, issues: issues)
        } catch {
            if case SourceError.unauthorized = error { credentials.forget(source.server) }
            return SourceRead(source: source, error: error)
        }
    }
}

/// The failures, one line each, or nil.
func errorText(_ reads: [SourceRead]) -> String? {
    let failures = reads.compactMap { read in read.error.map { "\(read.source.name): \($0.localizedDescription)" } }
    return failures.isEmpty ? nil : failures.joined(separator: "\n")
}

#if canImport(EventKit)
/// One sync: reads the issues, plans the changes, and applies them unless
/// `dryRun`. Each change goes to `say`, each warning to `warn`. Saves the
/// outcome for `status` and the menu (not for a dry run) and returns it.
@discardableResult
func runSync(_ paths: Paths, credentials: Credentials, dryRun: Bool, say: (String) -> Void, warn: (String) -> Void) -> SyncRecord {
    var summary = SyncRecord.load(path: paths.state)?.summary
    func finish(changes: Int = 0, error: String? = nil) -> SyncRecord {
        let record = SyncRecord(date: Date(), error: error, changes: changes, summary: summary)
        guard !dryRun else { return record }
        do { try record.save(path: paths.state) } catch { warn("can't save sync state: \(error.localizedDescription)") }
        return record
    }
    do {
        let config = try paths.loadConfig()
        let reads = try readSources(config, credentials)
        let read = reads.filter { $0.client != nil }
        if read.isEmpty { return finish(error: errorText(reads)) }
        summary = Summary(read.flatMap(\.issues))

        let store = RemindersStore()
        try store.requestAccess()
        let existing = store.managedReminders(list: config.list)
        var ended = Set<IssueRef>()
        for source in read {
            guard let client = source.client else { continue }
            // A lookup that fails leaves the rest of this source's reminders as they are
            do {
                for ref in issuesToLookUp(on: client.name, waiting: source.issues, existing: existing, exclude: source.source.exclude) {
                    switch try client.lookUp(ref) {
                    case .ended: ended.insert(ref)
                    case .missing: warn("\(ref.key): can't find this issue any more; its reminder is left as it is")
                    case .waiting: break
                    }
                }
            } catch {
                warn("\(client.name): \(error.localizedDescription); its closed issues are completed at the next sync")
            }
        }

        let desired = read.flatMap { source in source.issues.map { DesiredReminder($0, label: source.source.label, list: config.list) } }
        let actions = planSync(desired: desired, existing: existing, ended: ended)
        let verb = dryRun ? "would " : ""
        for action in actions {
            switch action {
            case .claim(_, let key, _): say("\(verb)claim \(key), made by the helper shortcut")
            case .create(let want): say("\(verb)create \(want.key): \(want.title)")
            case .update(_, let want): say("\(verb)update \(want.key): \(want.title)")
            case .reopen(_, let want): say("\(verb)reopen \(want.key): \(want.title)")
            case .complete(_, let key, let title, _): say("\(verb)complete \(key): \(title)")
            }
        }
        if !dryRun && !actions.isEmpty {
            var helper = SectionHelper()
            try store.apply(actions, createInSection: { helper.create($0, warn: warn) })
        }
        return finish(changes: actions.count, error: errorText(reads))
    } catch {
        return finish(error: error.localizedDescription)
    }
}

/// Puts new reminders in their repo's section with the helper shortcut,
/// while it works. Once a run fails, the rest of the sync makes reminders
/// with EventKit, outside sections.
struct SectionHelper {
    let shortcuts = Shortcuts()
    /// Nil until the first reminder asks whether the helper is there.
    private var works: Bool?

    mutating func create(_ want: DesiredReminder, warn: (String) -> Void) -> RemindersStore.HelperOutcome {
        guard let input = want.helperInput() else { return .notTried }
        if works == nil { works = (try? shortcuts.hasHelper()) ?? false }
        guard works == true else { return .notTried }
        do {
            try shortcuts.run(Shortcuts.helperName, input: input)
            return .made
        } catch {
            warn("\(Shortcuts.helperName): \(error.localizedDescription); new reminders go in the list without sections this time")
            works = false
            return .failed
        }
    }
}
#endif
