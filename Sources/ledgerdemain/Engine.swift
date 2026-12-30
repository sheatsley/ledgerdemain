// Reading issues and running a sync, shared by the CLI and the menu bar app.
import Foundation
import LedgerKit

/// Where the settings and the last-sync record live.
struct Paths {
    #if canImport(Security)
    /// Always the same file for the app and the command: see `fixedPath`.
    var config: String { Config.fixedPath() }
    private var mustExist: Bool { false }
    #else
    /// A config file given with --config, which must exist.
    var explicitConfig: String?
    var config: String { explicitConfig ?? Config.defaultPath() }
    private var mustExist: Bool { explicitConfig != nil }
    #endif
    var state: String { SyncRecord.defaultPath() }
    var signIns: SignIns { SignIns(path: config, keychain: Keychain()) }

    func loadConfig() throws -> Config {
        try Config.load(path: config, required: mustExist)
    }

    /// Which list and reminders are ledgerdemain's.
    var ownership: String { OwnershipRecord.defaultPath() }
}

struct NoSources: DescribedError {
    var description: String { "nothing is set up to read issues from. Add a source in Ledgerdemain's settings" }
}

/// Makes clients from the stored sign-ins, renewing GitHub's when they are
/// about to expire. Not thread safe: use one per queue.
final class Credentials {
    let tokens = TokenStore()
    private let signIns: SignIns

    init(_ paths: Paths) { signIns = paths.signIns }

    func client(for source: Source) throws -> IssueSource {
        let stored = try tokens.token(for: source.server)
        switch source.service {
        case .gitea:
            return GiteaClient(server: source.server, label: source.label, owners: source.owners, accounts: OwnerAccounts(), token: stored)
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
            try signIns.storeRenewed(renewed.stored, for: server)
            tokens.remember(renewed.stored, for: server)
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
    let last = SyncRecord.load(path: paths.state)
    var summary = last?.summary
    func finish(changes: Int = 0, error: String? = nil) -> SyncRecord {
        let record = SyncRecord(date: Date(), error: error, changes: changes, summary: summary)
        guard !dryRun else { return record }
        do { try record.save(path: paths.state) } catch { warn("can't save sync state: \(error.localizedDescription)") }
        return record
    }
    do {
        let config = try paths.loadConfig()
        let record = OwnershipRecord.load(path: paths.ownership)
        if record == nil && last == nil && !dryRun {
            // The first sync ever: there is no list of an older version to look for, now or later
            try OwnershipRecord(listName: config.list, listID: nil).save(path: paths.ownership)
        }
        let reads = try readSources(config, credentials)
        let read = reads.filter { $0.client != nil }
        if read.isEmpty { return finish(error: errorText(reads)) }
        summary = Summary(read.flatMap(\.issues))

        let store = RemindersStore()
        try store.requestAccess()

        // Which list is ledgerdemain's, and so which reminders
        let desired = read.flatMap { source in source.issues.map { DesiredReminder($0, label: source.source.label, list: config.list) } }
        let addressed = store.addressedReminders()
        if case .use(let id) = try chooseList(named: config.list, from: store.lists(), existing: addressed, desired: desired,
                                              record: record, updating: last != nil) {
            store.listID = id
        }
        let existing = ownReminders(addressed, listID: store.listID)
        if existing.count < addressed.count {
            warn("\(plural(addressed.count - existing.count, "reminder")) with a ledgerdemain address in other lists left alone")
        }
        /// Remembers which list is ledgerdemain's now. One that is gone stays
        /// on record until there is another: it may come back with its account.
        func remember() throws {
            if store.listID == nil && record != nil { return }
            let now = OwnershipRecord(listName: config.list, listID: store.listID)
            if !dryRun && now != record { try now.save(path: paths.ownership) }
        }
        try remember()

        var ended = Set<IssueRef>()
        for source in read {
            guard let client = source.client else { continue }
            // A lookup that fails leaves the rest of this source's reminders as they are
            do {
                for ref in issuesToLookUp(on: client.name, waiting: source.issues, existing: existing,
                                                exclude: source.source.exclude, owners: source.source.owners) {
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
        if !dryRun && !actions.isEmpty {
            // The list may be new, also when a later step of this failed
            defer { try? remember() }
            try store.apply(actions)
        }
        let now = dryRun ? existing : ownReminders(store.addressedReminders(), listID: store.listID)

        // Reminders mirror the issues: put each open one in its repo's
        // section, or back there if it was moved. Without ReminderKit they
        // stay as they are
        var sectionChanges = 0
        if RemindersStore.sectionsAvailable {
            let created = Set(actions.compactMap { action -> String? in
                if case .create(let want) = action { return want.key }
                return nil
            })
            let placements = sectionPlacements(desired: desired, existing: now, created: dryRun ? [] : created)
            let sections = Dictionary(placements.map { ($0.key, $0.section) }, uniquingKeysWith: { first, _ in first })
            let outcome = placeInSections(placements, store: store, apply: !dryRun)
            for key in outcome.placed { say(dryRun ? "would put \(key) in section \(sections[key] ?? "")" : "put \(key) in its section") }
            for key in outcome.movedBack { say(dryRun ? "would move \(key) back to section \(sections[key] ?? "")" : "moved \(key) back to its section") }
            if !dryRun { try store.retitle(outcome.retitled) }
            sectionChanges = outcome.changes
            if let failure = outcome.failure {
                warn("sections: \(failure); the rest stay where they are until the next sync")
            }

            // Then keep the sections in alphabetical order, which also puts
            // any section made in this sync in its place
            if RemindersStore.sectionOrderAvailable {
                let sort = sortSections(inList: config.list, store: store, apply: !dryRun)
                if let sorted = sort.sorted {
                    say("\(dryRun ? "would sort" : "sorted") sections: \(sorted.joined(separator: ", "))")
                    sectionChanges += 1
                }
                if let failure = sort.failure {
                    warn("section order: \(failure); the order stays as it is until the next sync")
                }
            }
        }
        return finish(changes: actions.count + sectionChanges, error: errorText(reads))
    } catch {
        return finish(error: error.localizedDescription)
    }
}
#endif
