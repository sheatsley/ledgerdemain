#if canImport(AppKit)
// The settings window: where Ledgerdemain reads issues from. It opens by
// itself the first time, when nothing is set up yet.
import AppKit
import LedgerKit
import SwiftUI

/// The window's state. Checks and sign-ins run in the background; every
/// published change happens on the main thread.
final class SettingsModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case checking
        /// GitHub showed a code; waiting for the person to enter it.
        case code(GitHubSignIn.Code)
        case failed(String)
        case done(String)
    }

    @Published var sources: [Source] = []
    /// Set when the file can't be read; the window then only shows this.
    @Published var fileError: String?
    @Published var phase: Phase = .idle

    // The new source
    @Published var service: Source.Service = .gitea
    @Published var server = ""
    @Published var token = ""
    @Published var label = ""

    private let paths: Paths
    private var config = Config()
    /// Called after a change, to sync.
    private let onChange: () -> Void
    /// Bumped to stop a sign-in that is waiting.
    private var attempt = 0

    init(paths: Paths, onChange: @escaping () -> Void) {
        self.paths = paths
        self.onChange = onChange
        reload()
    }

    func reload() {
        do {
            config = try paths.loadConfig()
            sources = config.sources
            fileError = nil
        } catch {
            fileError = "\(paths.config): \(error.localizedDescription)"
        }
    }

    var isBusy: Bool {
        switch phase {
        case .checking, .code: return true
        default: return false
        }
    }

    var hasGitHub: Bool { sources.contains { $0.service == .github } }

    /// Where Gitea makes tokens, once the address is valid.
    var tokenPage: URL? {
        (try? Source.checkServer(server)).flatMap { URL(string: $0 + "/user/settings/applications") }
    }

    func add() {
        let label: String, server: String
        do {
            label = try Source.checkLabel(self.label)
            server = service == .gitea ? try Source.checkServer(self.server) : Source.gitHubServer
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }
        if sources.contains(where: { $0.server == server }) {
            phase = .failed("\(Source.name(of: server)) is set up already. Remove it first to change it.")
            return
        }
        let source = Source(service: service, server: server, label: label)
        attempt += 1
        let current = attempt
        switch service {
        case .gitea:
            let token = self.token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else {
                phase = .failed("Paste the token from Gitea.")
                return
            }
            phase = .checking
            background(current) { try self.check(source, stored: token, access: token) }
        case .github:
            phase = .checking
            background(current) {
                let signIn = GitHubSignIn()
                let code = try signIn.start()
                DispatchQueue.main.async {
                    guard current == self.attempt else { return }
                    self.phase = .code(code)
                    self.openGitHub(code)
                }
                var interval = code.interval
                while current == self.attempt {
                    if Date() > code.expires { throw GitHubSignIn.Failure.expired }
                    Thread.sleep(forTimeInterval: TimeInterval(interval))
                    guard current == self.attempt else { return nil }
                    switch try signIn.poll(code, interval: interval) {
                    case .waiting(let next): interval = next
                    case .signedIn(let token): return try self.check(source, stored: token.stored, access: token.access)
                    }
                }
                return nil
            }
        }
    }

    /// Reads the source once with the new sign-in, then keeps both. Runs in
    /// the background; returns the line to show.
    private func check(_ source: Source, stored: String, access: String) throws -> String? {
        let client: IssueSource = source.service == .gitea
            ? GiteaClient(server: source.server, label: source.label, token: access)
            : GitHubClient(label: source.label, token: access)
        let summary = Summary(try client.waitingIssues())
        try TokenStore.save(stored, for: source.server)
        DispatchQueue.main.async {
            self.config.sources.append(source)
            self.save()
            self.server = ""
            self.token = ""
        }
        return "Added \(source.name): \(summary.headline.prefix(1).lowercased() + summary.headline.dropFirst())."
    }

    /// Copies the code and opens the page where it is entered.
    func openGitHub(_ code: GitHubSignIn.Code) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code.userCode, forType: .string)
        if let url = URL(string: code.verificationURL) { NSWorkspace.shared.open(url) }
    }

    func cancel() {
        attempt += 1
        phase = .idle
    }

    func remove(_ source: Source) {
        config.sources.removeAll { $0.server == source.server }
        try? TokenStore.delete(for: source.server)
        save()
    }

    /// Runs `work` off the main thread and shows its outcome, unless it was
    /// canceled meanwhile.
    private func background(_ current: Int, _ work: @escaping () throws -> String?) {
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Result { try work() }
            DispatchQueue.main.async {
                guard current == self.attempt else { return }
                switch outcome {
                case .success(let line): self.phase = line.map { .done($0) } ?? .idle
                case .failure(let error): self.phase = .failed(error.localizedDescription)
                }
            }
        }
    }

    private func save() {
        do {
            try config.save(path: paths.config)
            sources = config.sources
            Log.write("settings", "Sources: \(sources.map(\.name).joined(separator: ", "))")
            onChange()
        } catch {
            phase = .failed("Couldn’t save \(paths.config): \(error.localizedDescription)")
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            if let error = model.fileError {
                Section {
                    Text(error).foregroundStyle(.red).textSelection(.enabled)
                    Button("Read the File Again") { model.reload() }
                }
            } else {
                sourcesSection
                addSection
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var sourcesSection: some View {
        Section {
            if model.sources.isEmpty {
                Text("Nothing yet. Add GitHub or a Gitea server below.").foregroundStyle(.secondary)
            }
            ForEach(model.sources, id: \.server) { source in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(source.service == .github ? "GitHub" : source.name)
                        Text("Issues labeled \(source.label)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Remove") { model.remove(source) }.disabled(model.isBusy)
                }
            }
        } header: {
            Text("Read issues from")
        } footer: {
            Text("Ledgerdemain only reads issues. Reminders of a source you remove are left as they are.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var addSection: some View {
        Section("Add") {
            Picker("Service", selection: $model.service) {
                ForEach(Source.Service.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(model.isBusy)

            if model.service == .gitea {
                TextField("Server", text: $model.server, prompt: Text("https://gitea.example.com"))
                SecureField("Token", text: $model.token)
                HStack {
                    Text("Make a token for all repositories with one permission, issue: Read.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let page = model.tokenPage { Link("Make a Token…", destination: page).font(.caption) }
                }
            } else if model.hasGitHub {
                Text("GitHub is set up already.").foregroundStyle(.secondary)
            } else if !GitHubApp.isConfigured {
                Text("This build of Ledgerdemain can’t sign in to GitHub.").foregroundStyle(.secondary)
            } else {
                HStack {
                    Text("Ledgerdemain reads the repositories where its GitHub App is installed.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let install = URL(string: GitHubApp.installURL) { Link("Install…", destination: install).font(.caption) }
                }
            }
            TextField("Label", text: $model.label, prompt: Text("waiting-on-me"))
                .disabled(model.isBusy)

            status
            HStack {
                Spacer()
                if model.isBusy { Button("Cancel") { model.cancel() } }
                Button(model.service == .gitea ? "Check and Add" : "Sign In with GitHub") { model.add() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isBusy || (model.service == .github && (model.hasGitHub || !GitHubApp.isConfigured)))
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch model.phase {
        case .idle:
            EmptyView()
        case .checking:
            HStack { ProgressView().controlSize(.small); Text("Checking…").foregroundStyle(.secondary) }
        case .code(let code):
            VStack(alignment: .leading, spacing: 6) {
                Text("Enter this code on GitHub. It’s on the clipboard.").foregroundStyle(.secondary)
                HStack {
                    Text(code.userCode).font(.system(.title, design: .monospaced)).textSelection(.enabled)
                    Spacer()
                    Button("Open GitHub Again") { model.openGitHub(code) }
                }
                HStack { ProgressView().controlSize(.small); Text("Waiting for GitHub…").foregroundStyle(.secondary) }
            }
        case .failed(let message):
            Text(message).foregroundStyle(.red).textSelection(.enabled)
        case .done(let message):
            Text(message).foregroundStyle(.secondary)
        }
    }
}

/// Owns the settings window.
final class SettingsWindow {
    private var window: NSWindow?
    private let model: SettingsModel

    init(paths: Paths, onChange: @escaping () -> Void) {
        model = SettingsModel(paths: paths, onChange: onChange)
    }

    func show() {
        model.reload()
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "Ledgerdemain Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
#endif
