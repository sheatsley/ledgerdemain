// The command-line interface: token, status, show and sync.
import Foundation
import LedgerKit

let usage = """
usage: ledgerdemain <command> [--config PATH]

Keeps the open Gitea issues that have a label you choose in a Reminders list.
The Ledgerdemain menu bar app syncs in the background; these commands set it
up, show the issues and sync by hand.

commands:
  token           check a Gitea token and store it in the keychain
  status          show the version, settings, last sync and issues per repo
  show            print every waiting issue
  sync            update Reminders to match the issues
  sync --dry-run  print what sync would change, without changing anything
  --version       print the version

Settings come from \(Config.defaultPath()) (or $LEDGERDEMAIN_CONFIG),
which must set server to your Gitea server's address and label to the label.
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
        case "token", "status", "show", "sync":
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
    case "token":
        storeToken(paths)
    case "status":
        status(paths)
    case "show":
        show(paths)
    default:
        #if canImport(EventKit)
        let record = runSync(paths, tokens: TokenStore(), dryRun: dryRun, say: { print($0) }, warn: warn)
        if let error = record.error { fail(error) }
        print("\(localTime(record.date)) \(dryRun ? "dry run: " : "")\(plural(record.changes, "change")); \(record.outcome)")
        #else
        fail("sync needs macOS (EventKit); use show or status to check the issues here")
        #endif
    }
    exit(0)
}

/// Reads a token without echoing it, checks that it can read issues, and
/// stores it. From a pipe, it reads one line.
private func storeToken(_ paths: Paths) {
    #if canImport(Security)
    do {
        let (server, label) = try paths.loadConfig().required(paths)
        let input: String?
        if isatty(STDIN_FILENO) == 1 {
            input = getpass("Token for \(server) (not shown): ").map { String(cString: $0) }
        } else {
            input = readLine()
        }
        let token = (input ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if token.isEmpty { fail("no token given") }
        let issues = try GiteaClient(server: server, label: label, token: token).waitingIssues()
        try TokenStore.save(token, for: server)
        print("Stored in the keychain. \(Summary(issues).headline).")
    } catch {
        fail(error.localizedDescription)
    }
    #else
    fail("token needs macOS (the keychain); set LEDGERDEMAIN_TOKEN here instead")
    #endif
}

/// The waiting issues in the order `GiteaClient` sorts them, by repo.
private func issuesByRepo(_ issues: [GiteaIssue]) -> [(repo: String, issues: [GiteaIssue])] {
    var groups: [(repo: String, issues: [GiteaIssue])] = []
    for issue in issues {
        let repo = "\(issue.ref.owner)/\(issue.ref.repo)"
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
    print("server     \(config.server ?? "not set")\(config.exclude.isEmpty ? "" : " (skipping \(config.exclude.joined(separator: ", ")))")")
    print("label      \(config.label ?? "not set")")
    print("list       \(config.list)")
    #if canImport(EventKit)
    print("reminders  \(RemindersStore.accessDescription())")
    #endif
    if let last = SyncRecord.load(path: paths.state) {
        let outcome = last.error.map { "failed: \($0)" } ?? "\(plural(last.changes, "change")); \(last.outcome)"
        print("last sync  \(localTime(last.date)): \(outcome)")
    } else {
        print("last sync  never")
    }
    do {
        let groups = issuesByRepo(try loadIssues(try makeClient(config, paths, TokenStore()), config))
        print("issues     \(Summary(groups.flatMap(\.issues)).headline)")
        let width = groups.map(\.repo.count).max() ?? 0
        for group in groups {
            print("  \(group.repo.padding(toLength: width, withPad: " ", startingAt: 0))  \(group.issues.count)")
        }
    } catch {
        fail(error.localizedDescription)
    }
}

private func show(_ paths: Paths) {
    let issues: [GiteaIssue], label: String
    do {
        let config = try paths.loadConfig()
        let client = try makeClient(config, paths, TokenStore())
        issues = try loadIssues(client, config)
        label = client.label
    } catch {
        fail(error.localizedDescription)
    }
    if issues.isEmpty { print(Summary(issues).headline) }
    for (index, group) in issuesByRepo(issues).enumerated() {
        if index > 0 { print("") }
        print(group.repo)
        for issue in group.issues {
            let others = issue.labels(besides: label)
            print("  #\(issue.ref.number) \(issue.title)\(others.isEmpty ? "" : " [\(others.joined(separator: ", "))]")")
            print("      \(issue.url)")
        }
    }
}
