// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ledgerdemain",
    platforms: [.macOS(.v13)],
    targets: [
        // Ledger parsing, config and sync planning. Foundation only, so it
        // builds and tests on Linux too.
        .target(name: "LedgerKit", path: "Sources/LedgerKit"),
        // The CLI. Reminders access (EventKit) is compiled on macOS only.
        .executableTarget(
            name: "ledgerdemain",
            dependencies: ["LedgerKit"],
            path: "Sources/ledgerdemain",
            exclude: ["Info.plist"],
            linkerSettings: [
                // Embed Info.plist so macOS can show the Reminders access
                // prompt for this command-line tool
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Sources/ledgerdemain/Info.plist",
                ], .when(platforms: [.macOS])),
            ]
        ),
        .testTarget(name: "LedgerKitTests", dependencies: ["LedgerKit"], path: "Tests/LedgerKitTests"),
    ]
)
