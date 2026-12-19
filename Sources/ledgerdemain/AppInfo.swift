// App metadata, shared by the CLI's --version and the About window.
import Foundation
import LedgerKit

/// Values from the app bundle's Info.plist, which build.sh fills in (version,
/// commit, website, copyright). Placeholders when running outside the bundle,
/// such as `swift run` during development.
struct AppInfo {
    let name: String
    let version: String
    let commit: String
    let developer: String
    let website: URL
    let copyright: String

    static let current: AppInfo = {
        let info = bundle?.infoDictionary ?? [:]
        return AppInfo(
            name: info["CFBundleName"] as? String ?? "ledgerdemain",
            version: info["CFBundleShortVersionString"] as? String ?? "dev",
            commit: info["GitCommit"] as? String ?? "unknown",
            developer: info["Developer"] as? String ?? "Ryan Sheatsley",
            website: URL(string: info["ProjectWebsite"] as? String ?? "") ?? URL(string: "https://github.com/sheatsley/ledgerdemain")!,
            copyright: info["NSHumanReadableCopyright"] as? String ?? ""
        )
    }()

    /// The helper shortcut that comes with the app, signed for importing
    /// (see docs/sections.md). Nil outside the bundle, or in a build without it.
    static var helperShortcut: URL? {
        guard let url = bundle?.url(forResource: Shortcuts.helperName, withExtension: "shortcut"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// The .app bundle holding this executable, also when the CLI runs through
    /// Homebrew's symlink in its bin folder. Nil outside a bundle.
    private static var bundle: Bundle? {
        let executable = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
        let contents = executable.deletingLastPathComponent().deletingLastPathComponent()
        let app = contents.deletingLastPathComponent()
        guard contents.lastPathComponent == "Contents", app.pathExtension == "app" else { return nil }
        return Bundle(url: app)
    }
}
