// The command-line interface: status, show, sync, token and sign-in.
import Foundation
import LedgerKit

#if canImport(Security)
private let configOption = ""
private let configSource = "Settings come from \(Paths().config)."
#else
private let configOption = " [--config PATH]"
private let configSource = "Settings come from \(Config.defaultPath()) (or --config, or $LEDGERDEMAIN_CONFIG)."
#endif

let usage = """
usage: ledgerdemain <command>\(configOption)

Keeps the open issues that have a label you choose, on Gitea servers and
GitHub, in a Reminders list. The Ledgerdemain menu bar app syncs in the
background, and its settings window sets up where to read issues from. These
commands do the same by hand.

commands:
  status          show the version, settings, last sync and issues per repo
  show            print every waiting issue
  sync            update Reminders to match the issues
  sync --dry-run  print what sync would change, without changing anything
  use-list        say which list is Ledgerdemain's, when sync asks
  token [SERVER]  check a Gitea token and store it in the keychain
  sign-in         sign in to GitHub again, once it is set up as a source
  --version       print the version

\(configSource)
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
    var paths = Paths()
    var dryRun = false
    var command: String?
    var server: String?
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
            #if canImport(Security)
            fail("--config doesn't work on a Mac: the stored sign-ins are used only with \(paths.config)", code: 2)
            #else
            guard !args.isEmpty else { fail("--config needs a path", code: 2) }
            paths.explicitConfig = args.removeFirst()
            #endif
        case "--dry-run", "-n":
            dryRun = true
        case "token", "sign-in", "status", "show", "sync", "use-list":
            guard command == nil else { fail("one command at a time\n\(usage)", code: 2) }
            command = arg
        case _ where command == "token" && server == nil && !arg.hasPrefix("-"):
            server = arg
        default:
            fail("unknown argument \(arg)\n\(usage)", code: 2)
        }
    }
    guard let command else { fail("no command\n\(usage)", code: 2) }
    if dryRun && command != "sync" { fail("--dry-run goes with sync", code: 2) }
    #if canImport(Security)
    if ProcessInfo.processInfo.environment["LEDGERDEMAIN_CONFIG"]?.isEmpty == false {
        warn("LEDGERDEMAIN_CONFIG is ignored on a Mac; the settings come from \(paths.config)")
    }
    #endif

    switch command {
    case "token":
        storeToken(paths, server: server)
    case "sign-in":
        signIn(paths)
    case "status":
        status(paths)
    case "show":
        show(paths)
    case "use-list":
        useList(paths)
    default:
        #if canImport(EventKit)
        let record = runSync(paths, credentials: Credentials(paths), dryRun: dryRun, say: { print($0) }, warn: warn)
        if let error = record.error { fail(error) }
        print("\(localTime(record.date)) \(dryRun ? "dry run: " : "")\(plural(record.changes, "change")); \(record.outcome)")
        #else
        fail("sync needs macOS (EventKit); use show or status to check the issues here")
        #endif
    }
    exit(0)
}

#if canImport(Security)
/// Replacing a sign-in is for the person at the terminal, not for a script.
private func requireTerminal(_ command: String) {
    if isatty(STDIN_FILENO) == 0 { fail("\(command) replaces a stored sign-in, so it only works in a terminal", code: 2) }
}
#endif

/// Reads a token without echoing it, checks that it can read issues, and
/// stores it.
private func storeToken(_ paths: Paths, server: String?) {
    #if canImport(Security)
    requireTerminal("token")
    do {
        let gitea = try paths.loadConfig().sources.filter { $0.service == .gitea }
        let matches = server.map { name in gitea.filter { $0.name == Source.name(of: name) || $0.server == name } } ?? gitea
        guard let source = matches.first, matches.count == 1 else {
            if gitea.isEmpty { fail("no Gitea source is set up in \(paths.config)") }
            fail("name the server: \(gitea.map(\.name).joined(separator: ", "))", code: 2)
        }
        let input = getpass("Token for \(source.server) (not shown): ").map { String(cString: $0) }
        let token = (input ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if token.isEmpty { fail("no token given") }
        let client = GiteaClient(server: source.server, label: source.label, owners: source.owners, accounts: OwnerAccounts(), token: token)
        try client.checkUserPermission()
        let issues = try client.waitingIssues()
        try TokenStore.save(token, for: source.server)
        print("Stored in the keychain. \(Summary(issues).headline).")
    } catch {
        fail(error.localizedDescription)
    }
    #else
    fail("token needs macOS (the keychain); set LEDGERDEMAIN_TOKEN here instead")
    #endif
}

/// Signs in to GitHub with the device flow and stores the sign-in.
private func signIn(_ paths: Paths) {
    #if canImport(Security)
    requireTerminal("sign-in")
    do {
        guard let source = try paths.loadConfig().sources.first(where: { $0.service == .github }) else {
            fail("GitHub isn't set up in \(paths.config). Add it in Ledgerdemain's settings, which signs in too")
        }
        let signIn = GitHubSignIn()
        let code = try signIn.start()
        print("Enter this code at \(code.verificationURL): \(code.userCode)")
        print("Waiting for GitHub…")
        var interval = code.interval
        while true {
            if Date() > code.expires { throw GitHubSignIn.Failure.expired }
            sleep(UInt32(interval))
            switch try signIn.poll(code, interval: interval) {
            case .waiting(let next):
                interval = next
            case .signedIn(let token):
                try TokenStore.save(token.stored, for: Source.gitHubServer)
                let issues = try GitHubClient(label: source.label, token: token.access).waitingIssues()
                print("Signed in. \(Summary(issues).headline).")
                if !GitHubApp.installURL.isEmpty {
                    print("Ledgerdemain sees repos where its app is installed: \(GitHubApp.installURL)")
                }
                return
            }
        }
    } catch {
        fail(error.localizedDescription)
    }
    #else
    fail("sign-in needs macOS (the keychain)")
    #endif
}

/// Asks which list with the configured name is ledgerdemain's, and remembers it.
private func useList(_ paths: Paths) {
    #if canImport(EventKit)
    if isatty(STDIN_FILENO) == 0 { fail("use-list asks a question, so it only works in a terminal", code: 2) }
    do {
        let name = try paths.loadConfig().list
        let store = RemindersStore()
        try store.requestAccess()
        let lists = store.lists().filter { $0.name == name }
        if lists.isEmpty { fail("Reminders has no list named \(name); the next sync makes it") }
        let reminders = store.addressedReminders()
        print("Ledgerdemain will write your issues to the list you choose, and complete and change its own reminders there. Don't choose one that somebody else shares with you.")
        for (index, list) in lists.enumerated() {
            let count = ownReminders(reminders, listID: list.id).count
            print("  \(index + 1)  \(list.name) in \(list.account), \(plural(count, "reminder")) with Ledgerdemain's address")
        }
        print("Which one is Ledgerdemain's? Type its number, or press Return for none: ", terminator: "")
        fflush(stdout)
        guard let choice = readLine().flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }), lists.indices.contains(choice - 1) else {
            fail("nothing changed")
        }
        try OwnershipRecord(listName: name, listID: lists[choice - 1].id).save(path: paths.ownership)
        print("Ledgerdemain uses that list from the next sync.")
    } catch {
        fail(error.localizedDescription)
    }
    #else
    fail("use-list needs macOS (EventKit)")
    #endif
}

/// The waiting issues by repo, in the order the clients sort them.
private func issuesByRepo(_ issues: [RemoteIssue], withServer: Bool = true) -> [(repo: String, issues: [RemoteIssue])] {
    var groups: [(repo: String, issues: [RemoteIssue])] = []
    for issue in issues {
        let repo = (withServer ? "\(issue.ref.server)/" : "") + "\(issue.ref.owner)/\(issue.ref.repo)"
        if groups.last?.repo == repo { groups[groups.count - 1].issues.append(issue) } else { groups.append((repo, [issue])) }
    }
    return groups
}

private func status(_ paths: Paths) {
    print("ledgerdemain \(AppInfo.current.version)")
    let config: Config
    do {
        config = try paths.loadConfig()
    } catch {
        fail("\(paths.config): \(error.localizedDescription)")
    }
    print("config     \(paths.config)\(FileManager.default.fileExists(atPath: paths.config) ? "" : " (none)")")
    for source in config.sources {
        let skipping = source.exclude.isEmpty ? "" : ", skipping \(source.exclude.joined(separator: ", "))"
        let owners = source.owners.isEmpty ? "" : ", repos of \(source.owners.joined(separator: ", "))"
        print("source     \(source.service.title) \(source.name), label \(source.label)\(owners)\(skipping)")
    }
    if config.sources.isEmpty { print("source     none") }
    print("list       \(config.list)")
    #if canImport(EventKit)
    print("reminders  \(RemindersStore.accessDescription())")
    print("sections   \(RemindersStore.sectionsAvailable ? "one per repo\(RemindersStore.sectionOrderAvailable ? ", A to Z" : "") (Apple's private ReminderKit)" : "unavailable on this macOS; reminders are titled <repo>: <issue title>")")
    #endif
    if let last = SyncRecord.load(path: paths.state) {
        let outcome = last.error.map { "failed: \($0)" } ?? "\(plural(last.changes, "change")); \(last.outcome)"
        print("last sync  \(localTime(last.date)): \(outcome)")
    } else {
        print("last sync  never")
    }
    do {
        var failed = false
        for read in try readSources(config, Credentials(paths)) {
            if let error = read.error {
                print("\(read.source.name): \(error.localizedDescription)")
                failed = true
                continue
            }
            let groups = issuesByRepo(read.issues, withServer: false)
            print("\(read.source.name): \(Summary(read.issues).headline)")
            let width = groups.map(\.repo.count).max() ?? 0
            for group in groups {
                print("  \(group.repo.padding(toLength: width, withPad: " ", startingAt: 0))  \(group.issues.count)")
            }
        }
        if failed { exit(1) }
    } catch {
        fail(error.localizedDescription)
    }
}

private func show(_ paths: Paths) {
    let reads: [SourceRead]
    do {
        reads = try readSources(try paths.loadConfig(), Credentials(paths))
    } catch {
        fail(error.localizedDescription)
    }
    let issues = reads.flatMap(\.issues)
    if issues.isEmpty { print(Summary(issues).headline) }
    var index = 0
    for read in reads {
        for group in issuesByRepo(read.issues) {
            if index > 0 { print("") }
            index += 1
            print(group.repo)
            for issue in group.issues {
                let others = issue.labels(besides: read.source.label)
                print("  #\(issue.ref.number) \(issue.title)\(others.isEmpty ? "" : " [\(others.joined(separator: ", "))]")")
                print("      \(issue.url)")
            }
        }
    }
    if let error = errorText(reads) { fail(error) }
}
