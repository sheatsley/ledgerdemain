// Entry point. Launched as an app (by Finder, Open at Login or `open`), it is
// the menu bar app; run from a terminal or with arguments, it is the CLI.
import Foundation
#if canImport(AppKit)
import AppKit
#endif

// macOS can add a process serial number argument when it launches an app
let arguments = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-psn_") }

// No arguments and no terminal attached means macOS launched the app
if arguments.isEmpty && isatty(STDIN_FILENO) == 0 {
    #if canImport(AppKit)
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
    #else
    runCLI(["--help"])
    #endif
} else {
    runCLI(Array(arguments))
}
