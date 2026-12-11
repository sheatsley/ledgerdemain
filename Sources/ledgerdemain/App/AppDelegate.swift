#if canImport(AppKit)
// The menu bar app: owns the menu bar item, its menu, the About window, and
// the background syncing that `ledgerdemain watch` used to do.
import AppKit
import LedgerKit
import SwiftUI

/// Syncs at launch, whenever a ledger changes on disk, and every 15 minutes,
/// and rebuilds the menu each time it opens so its status lines are current.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var aboutWindow: NSWindow?

    private let paths = Paths()
    /// Every sync runs on this one queue, so syncs never overlap.
    private let queue = DispatchQueue(label: "ledgerdemain.sync")
    private var watcher: LedgerWatcher?
    private var timer: DispatchSourceTimer?
    /// Syncs started but not finished. Main thread only.
    private var syncsRunning = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.start()
        let info = AppInfo.current
        Log.write("app", "Launched \(info.name) \(info.version) (\(info.commit)) on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")

        // Menu bar item with a template icon, so macOS picks its color
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = MenuBarIcon.make()
        menu.delegate = self
        statusItem.menu = menu

        // Watch the scan roots read at launch; changing roots needs a relaunch
        let roots: [String]
        do {
            roots = try Config.load(path: paths.config).roots
        } catch {
            Log.write("config", "\(error); watching the default roots")
            roots = Config.defaults().roots
        }
        watcher = LedgerWatcher(roots: roots, queue: queue) { [weak self] in
            Log.write("watch", "A ledger changed")
            self?.sync()
        }
        Log.write("watch", "Watching \(roots.joined(separator: ", "))")

        // Full sync every 15 minutes as a backstop
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 900, repeating: 900, leeway: .seconds(30))
        timer.setEventHandler { [weak self] in self?.sync() }
        timer.resume()
        self.timer = timer

        // First sync now; it asks for Reminders access the first time
        sync()
    }

    /// Queues a sync. Safe to call from any thread.
    private func sync() {
        DispatchQueue.main.async { self.syncsRunning += 1 }
        queue.async { [paths] in
            let record = runSync(paths, dryRun: false,
                                 say: { Log.write("sync", $0) },
                                 warn: { Log.write("warning", $0) })
            if let error = record.error {
                Log.write("sync", "Failed: \(error)")
            } else {
                Log.write("sync", "\(plural(record.changes, "change")), \(plural(record.ledgers, "ledger"))")
            }
            DispatchQueue.main.async { self.syncsRunning -= 1 }
        }
    }

    // MARK: - Menu

    /// Called just before the menu opens. Rebuilds every item from the
    /// ledgers on disk and the last sync's record.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        // Status lines: what's waiting, then the last sync
        do {
            let (_, _, loaded) = try loadAll(paths)
            let summary = Summary(loaded)
            addStatusLine(summary.headline)
            let skipped = loaded.filter { !$0.isSynced }
            if !skipped.isEmpty {
                addStatusLine("\(plural(skipped.count, "ledger")) skipped",
                              toolTip: skipped.map { "\($0.source.name): \($0.warnings.first ?? "skipped")" }.joined(separator: "\n"))
            }
        } catch {
            addStatusLine("Settings file has an error", toolTip: "\(error)")
        }
        let lastSync = lastSyncLine()
        addStatusLine(lastSync.text, toolTip: lastSync.toolTip)
        if RemindersStore.isDenied {
            addStatusLine("No access to Reminders")
            addAction("Allow Access in System Settings…", #selector(openPrivacySettings))
        }
        menu.addItem(.separator())

        // Actions
        addAction("Sync Now", #selector(syncClicked), enabled: syncsRunning == 0)
        addAction("Open Reminders", #selector(openReminders))
        menu.addItem(.separator())

        addAction("Open at Login", #selector(toggleOpenAtLogin)).state = LoginItem.isEnabled ? .on : .off
        menu.addItem(.separator())

        addAction("About \(AppInfo.current.name)", #selector(showAbout))
        menu.addItem(NSMenuItem(title: "Quit \(AppInfo.current.name)",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
    }

    /// "Syncing…", "Last sync: Today, 9:41 AM", or a failure with its reason
    /// in the tooltip.
    private func lastSyncLine() -> (text: String, toolTip: String?) {
        if syncsRunning > 0 { return ("Syncing…", nil) }
        guard let last = SyncRecord.load(path: paths.state) else { return ("Not synced yet", nil) }
        let when = menuTimestamp(last.date)
        if let error = last.error { return ("Sync failed: \(when)", error) }
        return ("Last sync: \(when)", "\(plural(last.changes, "change")), \(plural(last.ledgers, "ledger"))")
    }

    /// Formats a date like Time Machine's menu: "Today, 9:41 AM".
    private func menuTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    /// Adds a gray, unclickable line, like Time Machine's "Latest Backup".
    private func addStatusLine(_ text: String, toolTip: String? = nil) {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.toolTip = toolTip
        menu.addItem(item)
    }

    /// Adds a clickable item that calls `action` on this object.
    @discardableResult
    private func addAction(_ title: String, _ action: Selector, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = enabled
        menu.addItem(item)
        return item
    }

    // MARK: - Actions

    @objc private func syncClicked() {
        Log.write("menu", "Sync Now clicked")
        sync()
    }

    @objc private func openReminders() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    @objc private func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleOpenAtLogin() {
        do {
            try LoginItem.setEnabled(!LoginItem.isEnabled)
            Log.write("login", "Open at Login is now \(LoginItem.isEnabled ? "on" : "off")")
        } catch {
            Log.write("login", "Couldn’t change Open at Login: \(error)")
            showError("Couldn’t Change Open at Login", error)
        }
    }

    /// Shows the About window without activating the app, like About This
    /// Mac, so Stage Manager doesn't treat it as a new stage.
    @objc private func showAbout() {
        if aboutWindow == nil {
            let panel = AboutPanel(
                contentRect: .zero,
                styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.titlebarAppearsTransparent = true
            panel.titleVisibility = .hidden
            panel.isMovableByWindowBackground = true
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.contentViewController = NSHostingController(rootView: AboutView())
            panel.center()
            aboutWindow = panel
        }
        aboutWindow?.orderFrontRegardless()
        aboutWindow?.makeKey()
    }

    private func showError(_ title: String, _ error: Error) {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}

/// The About window. A non-activating panel takes keyboard focus without
/// activating the app, and handles ⌘W and Esc itself since a menu bar app
/// has no menu bar of its own.
final class AboutPanel: NSPanel {
    override func cancelOperation(_ sender: Any?) {
        close()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            close()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
#endif
