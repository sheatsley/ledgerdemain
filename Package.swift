// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ledgerdemain",
    platforms: [.macOS(.v14)],
    targets: [
        // Ledger parsing, config and sync planning. Foundation only, so it
        // builds and tests on Linux too.
        .target(name: "LedgerKit", path: "Sources/LedgerKit"),
        // The menu bar app and the CLI in one executable. scripts/build.sh
        // wraps it in Ledgerdemain.app. The app, Reminders (EventKit) and the
        // watcher are compiled on macOS only.
        .executableTarget(name: "ledgerdemain", dependencies: ["LedgerKit"], path: "Sources/ledgerdemain"),
        .testTarget(name: "LedgerKitTests", dependencies: ["LedgerKit"], path: "Tests/LedgerKitTests"),
    ]
)
