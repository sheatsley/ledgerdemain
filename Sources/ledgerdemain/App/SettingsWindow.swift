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
    /// The server of the source being edited, or nil when adding.
    @Published var editing: String?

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

    /// Whether the form can go on with the stored token: the source being
    /// edited is still on the same server.
    var keepsToken: Bool {
        guard let edited, let server = try? Source.checkServer(server) else { return false }
        return Source(service: service, server: server, label: label).keepsSignIn(of: edited)
    }

    /// Fills the form with a source to change it. Its token stays unless a
    /// new one is pasted or the server changes.
    func edit(_ source: Source) {
        cancel()
        editing = source.server
        service = source.service
        server = source.service == .gitea ? source.server : ""
        token = ""
        label = source.label
    }

    /// Leaves editing and empties the form.
    func stopEditing() {
        cancel()
        editing = nil
        server = ""
        token = ""
        label = ""
    }

    /// The source being edited.
    var edited: Source? { editing.flatMap { old in sources.first { $0.server == old } } }

    func add() {
        let label: String, server: String
        do {
            label = try Source.checkLabel(self.label)
            server = service == .gitea ? try Source.checkServer(self.server) : Source.gitHubServer
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }
        if server != editing, sources.contains(where: { $0.server == server }) {
            phase = .failed("\(Source.name(of: server)) is set up already. Edit that one instead.")
            return
        }
        let old = edited
        let source = Source(service: service, server: server, label: label, exclude: old?.exclude ?? [], owners: old?.owners ?? [])
        do {
            if let old { try source.checkMove(from: old) }
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }
        attempt += 1
        let current = attempt
        let token = self.token.trimmingCharacters(in: .whitespacesAndNewlines)
        if let old, source.keepsSignIn(of: old), token.isEmpty || old.service == .github {
            // Keep the stored sign-in
            phase = .checking
            background(current) {
                let stored = try TokenStore().token(for: old.server)
                guard old.service == .github else {
                    return try self.check(source, current, replacing: old, access: stored)
                }
                guard var signIn = GitHubToken(stored: stored) else {
                    throw TokenError.keychain("the stored GitHub sign-in can't be read. Remove GitHub and add it again")
                }
                if signIn.needsRefresh() {
                    // Renewing retires the old token: keep the new one at once,
                    // even after Cancel
                    signIn = try GitHubSignIn().refresh(signIn)
                    try self.paths.signIns.storeRenewed(signIn.stored, for: old.server)
                }
                return try self.check(source, current, replacing: old, access: signIn.access)
            }
            return
        }
        switch service {
        case .gitea:
            guard !token.isEmpty else {
                phase = .failed(old == nil ? "Paste the token from Gitea." : "Paste a token for the new server.")
                return
            }
            phase = .checking
            background(current) { try self.check(source, current, replacing: old, signIn: token, access: token) }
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
                while self.isCurrent(current) {
                    if Date() > code.expires { throw GitHubSignIn.Failure.expired }
                    Thread.sleep(forTimeInterval: TimeInterval(interval))
                    guard self.isCurrent(current) else { return nil }
                    switch try signIn.poll(code, interval: interval) {
                    case .waiting(let next): interval = next
                    case .signedIn(let token): return try self.check(source, current, signIn: token.stored, access: token.access)
                    }
                }
                return nil
            }
        }
    }

    /// Reads the source once with `access`, then keeps it and `signIn` (nil
    /// keeps the stored one), in place of `old` when editing. Keeps nothing if
    /// it was canceled meanwhile. Runs in the background; returns the line to
    /// show.
    private func check(_ source: Source, _ current: Int, replacing old: Source? = nil, signIn: String? = nil, access: String) throws -> String? {
        let client: IssueSource
        switch source.service {
        case .gitea:
            let gitea = GiteaClient(server: source.server, label: source.label, owners: source.owners, accounts: OwnerAccounts(), token: access)
            try gitea.checkUserPermission()
            client = gitea
        case .github:
            client = GitHubClient(label: source.label, token: access)
        }
        let summary = Summary(try client.waitingIssues())
        // Cancel runs on the main thread too, so it comes before all of this or
        // after it
        let kept = try DispatchQueue.main.sync { () throws -> Bool in
            guard current == self.attempt else { return false }
            self.changed(to: try self.paths.signIns.save(source, replacing: old, signIn: signIn, in: self.config))
            self.editing = nil
            self.server = ""
            self.token = ""
            return true
        }
        guard kept else { return nil }
        let found = summary.headline.prefix(1).lowercased() + summary.headline.dropFirst()
        return "\(old == nil ? "Added" : "Saved") \(source.name): \(found)."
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
        if editing == source.server { stopEditing() }
        do {
            changed(to: try paths.signIns.remove(source, from: config))
            phase = .idle
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// Whether this attempt is still wanted. Call it off the main thread.
    private func isCurrent(_ current: Int) -> Bool {
        DispatchQueue.main.sync { current == attempt }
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

    /// Shows a config that was just saved, and syncs.
    private func changed(to config: Config) {
        self.config = config
        sources = config.sources
        Log.write("settings", "Sources: \(sources.map(\.name).joined(separator: ", "))")
        onChange()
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
                    Button("Edit") { model.edit(source) }.disabled(model.isBusy || model.editing == source.server)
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
        Section(model.edited.map { "Edit \($0.service == .github ? "GitHub" : $0.name)" } ?? "Add") {
            Picker("Service", selection: $model.service) {
                ForEach(Source.Service.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(model.isBusy || model.editing != nil)

            if model.service == .gitea {
                TextField("Server", text: $model.server, prompt: Text("https://gitea.example.com"))
                SecureField("Token", text: $model.token,
                            prompt: model.editing == nil ? nil
                                : Text(model.keepsToken ? "Leave empty to keep the current one" : "A new server needs its own token"))
                HStack {
                    Text("Make a token for all repositories with two permissions, issue: Read and user: Read.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let page = model.tokenPage { Link("Make a Token…", destination: page).font(.caption) }
                }
                if model.editing != nil {
                    Text("A new server makes new reminders; the old server’s reminders are left as they are.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if model.editing != nil {
                Text("GitHub keeps its sign-in. To sign in again, remove GitHub and add it.")
                    .font(.caption).foregroundStyle(.secondary)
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
                if model.isBusy {
                    Button("Cancel") { model.cancel() }
                } else if model.editing != nil {
                    Button("Cancel") { model.stopEditing() }
                }
                if model.editing != nil {
                    Button("Check and Save") { model.add() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.isBusy)
                } else {
                    Button(model.service == .gitea ? "Check and Add" : "Sign In with GitHub") { model.add() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.isBusy || (model.service == .github && (model.hasGitHub || !GitHubApp.isConfigured)))
                }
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
