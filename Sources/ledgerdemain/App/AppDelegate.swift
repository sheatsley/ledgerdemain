#if canImport(AppKit)
// The menu bar app: owns the menu bar item, its menu, the About window, and
// the background syncing.
import AppKit
import LedgerKit
import SwiftUI

/// Syncs at launch and every 5 minutes, and rebuilds the menu each time it
/// opens from the last sync's record.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var aboutWindow: NSWindow?

    private let paths = Paths()
    /// Every sync runs on this one queue, so syncs never overlap.
    private let queue = DispatchQueue(label: "ledgerdemain.sync")
    /// Used on `queue` only.
    private let credentials = Credentials()
    private var settings: SettingsWindow?
    /// The last sync's warnings, so the log gets each one once. `queue` only.
    private var lastWarnings: [String] = []
    private var timer: DispatchSourceTimer?
    /// Syncs started but not finished. Main thread only.
    private var syncsRunning = 0
    /// True while Shortcuts doesn't have the helper shortcut and the app
    /// can offer it. Main thread only.
    private var helperMissing = false
    /// The helper whose import prompt the app opened by itself, so it does
    /// that once per helper version.
    private static let offeredHelperKey = "OfferedHelperShortcut"

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.start()
        let info = AppInfo.current
        Log.write("app", "Launched \(info.name) \(info.version) (\(info.commit)) on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")

        // Menu bar item with a template icon, so macOS picks its color
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = MenuBarIcon.make()
        menu.delegate = self
        statusItem.menu = menu
        NSApp.mainMenu = Self.keyboardMenu()

        // Gitea can't tell the app about changes, so ask it every 5 minutes
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 300, repeating: 300, leeway: .seconds(15))
        timer.setEventHandler { [weak self] in self?.sync() }
        timer.resume()
        self.timer = timer

        settings = SettingsWindow(paths: paths) { [weak self] in self?.sync(retryToken: true) }
        offerHelperShortcut()
        // Nothing set up yet: open the settings instead of failing to sync
        if let config = try? paths.loadConfig(), config.sources.isEmpty {
            Log.write("app", "No sources yet; opening the settings")
            settings?.show()
            return
        }

        // First sync now; it asks for Reminders access the first time
        sync()
    }

    /// Queues a sync. `retryToken` reads the keychain again even after a
    /// refusal. Safe to call from any thread.
    private func sync(retryToken: Bool = false) {
        DispatchQueue.main.async { self.syncsRunning += 1 }
        queue.async { [self] in
            if retryToken { credentials.forget() }
            var warnings: [String] = []
            let record = runSync(paths, credentials: credentials, dryRun: false,
                                 say: { Log.write("sync", $0) },
                                 warn: { warnings.append($0) })
            for warning in warnings where !lastWarnings.contains(warning) { Log.write("warning", warning) }
            lastWarnings = warnings
            if let error = record.error {
                Log.write("sync", "Failed: \(error)")
            } else {
                Log.write("sync", "\(plural(record.changes, "change")); \(record.outcome)")
            }
            let missing = helperIsMissing()
            DispatchQueue.main.async {
                self.syncsRunning -= 1
                if let missing { self.helperMissing = missing }
            }
        }
    }

    /// True when the app has the helper shortcut to offer and Shortcuts
    /// doesn't have it; nil when `shortcuts list` fails. Blocks: call it on
    /// `queue`.
    private func helperIsMissing() -> Bool? {
        guard AppInfo.helperShortcut != nil else { return false }
        return (try? Shortcuts().hasHelper()).map { !$0 }
    }

    /// Opens the helper shortcut that comes with the app, once per helper
    /// version, when Shortcuts doesn't have it, so adding it takes one
    /// click. After that, the menu offers it while it is missing. Without
    /// it, reminders go in the list without sections. Runs `shortcuts list`
    /// off the main thread, before the first sync.
    private func offerHelperShortcut() {
        queue.async {
            let has: Bool
            do {
                has = try Shortcuts().hasHelper()
            } catch {
                Log.write("sections", "Can't check for the helper shortcut: \(error.localizedDescription)")
                return
            }
            if has {
                Log.write("sections", "Found \(Shortcuts.helperName); new reminders go in their repo's section")
                return
            }
            guard let file = AppInfo.helperShortcut else {
                Log.write("sections", "No \(Shortcuts.helperName), and this build doesn't include it; reminders go in the list without sections")
                return
            }
            DispatchQueue.main.async {
                self.helperMissing = true
                let defaults = UserDefaults.standard
                guard defaults.string(forKey: Self.offeredHelperKey) != Shortcuts.helperName else {
                    Log.write("sections", "No \(Shortcuts.helperName); the menu offers it")
                    return
                }
                Log.write("sections", "No \(Shortcuts.helperName); opening it so Shortcuts can add it")
                defaults.set(Shortcuts.helperName, forKey: Self.offeredHelperKey)
                NSWorkspace.shared.open(file)
            }
        }
    }

    /// A menu bar app shows no main menu, but text fields find ⌘X, ⌘C, ⌘V,
    /// ⌘A and ⌘Z through it. Without it, nothing can be pasted into the
    /// settings window.
    private static func keyboardMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let main = NSMenu()
        for submenu in [NSMenu(title: AppInfo.current.name), edit, window] {
            let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
            item.submenu = submenu
            main.addItem(item)
        }
        return main
    }

    // MARK: - Menu

    /// Called just before the menu opens. Rebuilds every item from the last
    /// sync's record.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        // Status lines: what's waiting, then the last sync
        let last = SyncRecord.load(path: paths.state)
        if let summary = last?.summary { addStatusLine(summary.headline) }
        let lastSync = lastSyncLine(last)
        addStatusLine(lastSync.text, toolTip: lastSync.toolTip)
        if RemindersStore.isDenied {
            addStatusLine("No access to Reminders")
            addAction("Allow Access in System Settings…", #selector(openPrivacySettings))
        }
        menu.addItem(.separator())

        // Actions
        addAction("Sync Now", #selector(syncClicked), enabled: syncsRunning == 0)
        addAction("Open Reminders", #selector(openReminders))
        if helperMissing { addAction("Add Section Helper Shortcut…", #selector(addHelperShortcut)) }
        menu.addItem(.separator())

        addAction("Settings…", #selector(showSettings)).keyEquivalent = ","
        addAction("Open at Login", #selector(toggleOpenAtLogin)).state = LoginItem.isEnabled ? .on : .off
        menu.addItem(.separator())

        addAction("About \(AppInfo.current.name)", #selector(showAbout))
        menu.addItem(NSMenuItem(title: "Quit \(AppInfo.current.name)",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
    }

    /// "Syncing…", "Last sync: Today, 9:41 AM", or a failure with its reason
    /// in the tooltip.
    private func lastSyncLine(_ last: SyncRecord?) -> (text: String, toolTip: String?) {
        if syncsRunning > 0 { return ("Syncing…", nil) }
        guard let last else { return ("Not synced yet", nil) }
        let when = menuTimestamp(last.date)
        if let error = last.error { return ("Sync failed: \(when)", error) }
        return ("Last sync: \(when)", plural(last.changes, "change"))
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
        sync(retryToken: true)
    }

    @objc private func showSettings() {
        settings?.show()
    }

    @objc private func openReminders() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    @objc private func addHelperShortcut() {
        Log.write("menu", "Add Section Helper Shortcut clicked")
        if let file = AppInfo.helperShortcut { NSWorkspace.shared.open(file) }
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
