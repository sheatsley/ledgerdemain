// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ledgerdemain",
    platforms: [.macOS(.v14)],
    targets: [
        // Reading issues, config and sync planning. Foundation only, so it
        // builds and tests on Linux too.
        .target(name: "LedgerKit", path: "Sources/LedgerKit"),
        // The menu bar app and the CLI in one executable. scripts/build.sh
        // wraps it in Ledgerdemain.app. The app, Reminders (EventKit) and
        // the keychain are compiled on macOS only.
        // Reminders sections through Apple's private ReminderKit, loaded at
        // run time. Objective-C, so a target of its own; empty off macOS.
        .target(name: "ReminderKitBridge", path: "Sources/ReminderKitBridge"),
        .executableTarget(name: "ledgerdemain",
                          dependencies: [
                              "LedgerKit",
                              .target(name: "ReminderKitBridge", condition: .when(platforms: [.macOS])),
                          ],
                          path: "Sources/ledgerdemain"),
        .testTarget(name: "LedgerKitTests", dependencies: ["LedgerKit"], path: "Tests/LedgerKitTests"),
    ]
)
