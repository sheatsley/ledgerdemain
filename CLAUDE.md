# CLAUDE.md

ledgerdemain is a macOS menu bar app (`Ledgerdemain.app`) that scans `~/repos/*/ledger.md`, reads each ledger's `## Waiting on Ryan` section, and syncs it into one Reminders list (`ledgerdemain`) with EventKit. It syncs at launch, on FSEvents and every 15 minutes, and runs on Ryan's Mac mini, installed as a cask from `sheatsley/tap`. The same executable is the `ledgerdemain` CLI (`status`, `show`, `sync`) when run from a terminal or with arguments; the cask links it. The structure, About window and release flow follow Ryan's Stagehand app (github.com/sheatsley/stagehand). The repo is public. Cloned at `~/repos/ledgerdemain`. User docs are in `README.md`, the ledger format in `docs/format.md`. Open TODOs and decisions are in `ledger.md`.

## Layout

- `Sources/LedgerKit/`: ledger parsing (`Ledger.swift`), the optional config file (`Config.swift`), scanning and reading ledgers (`Load.swift`), sync planning (`Sync.swift`), the menu's counts (`Summary.swift`) and the last-sync record (`State.swift`). Foundation only, so it builds and tests on Linux.
- `Sources/ledgerdemain/`: `main.swift` picks app or CLI; `CLI.swift`; `Engine.swift` (loading and one sync, shared); the EventKit store (`RemindersStore.swift`) and the FSEvents watcher (`Watcher.swift`), macOS only.
- `Sources/ledgerdemain/App/`: the menu bar app (AppKit, SwiftUI About window, login item, log at `~/Library/Logs/Ledgerdemain/`), compiled on macOS only. `MenuBarIcon.swift` and `AppIconArt.swift` are placeholders until Ryan picks an icon (style notes: Stagehand's icon).
- `Resources/Info.plist`: the app's Info.plist template (Reminders usage strings, `LSUIElement`); `scripts/build.sh` fills it in. `Resources/AppIcon.png`, if present, becomes the app icon.
- `Tests/LedgerKitTests/`: swift-testing unit tests for LedgerKit (the Command Line Tools ship swift-testing but not XCTest).
- `docs/format.md`: the ledger format. Its rules match Ryan's private ledger template; keep its examples generic.
- `packaging/homebrew/cask.rb`: the cask template; `scripts/update-tap.sh` fills it in.
- `CHANGELOG.md`: Keep a Changelog, with an `## [Unreleased]` section at the top; release notes come from it.

## Toolchain

- Swift tools 5.9, macOS 14+, Apple silicon, Xcode Command Line Tools only (no Xcode project). No third-party dependencies. Bundle ID `me.sheatsley.ledgerdemain`; ad-hoc signed (no Developer ID, not notarized).
- In the cloud there is no Swift toolchain on the host; use the `swift:6.0-noble` Docker image (see Commands).

## Commands

- Test: `swift test`. Safe anywhere. In the cloud: `docker run --rm -v "$PWD":/src -w /src swift:6.0-noble swift test` (start `dockerd` first if `docker info` fails).
- Check ledgers: `swift run ledgerdemain status` and `show` (add `--config <file>` with `roots = [...]` to scan test folders). Work on Linux too.
- Sync: `swift run ledgerdemain sync [--dry-run]`. macOS only; needs Reminders access (from a terminal, the terminal app's).
- Build the app: `make build` (`scripts/build.sh`: release build, bundle, Info.plist, ad-hoc signing) gives `build/Ledgerdemain.app`; `make run` builds and launches it. Mac only. Logs: `tail -f ~/Library/Logs/Ledgerdemain/ledgerdemain.log`.
- Release: move `[Unreleased]` in `CHANGELOG.md` to `[X.Y.Z] - YYYY-MM-DD`, merge, then on the Mac `make release VERSION=X.Y.Z`. It tests, builds, zips, makes and pushes a signed `vX.Y.Z` tag, publishes the GitHub release with the changelog section as notes, then runs `scripts/update-tap.sh X.Y.Z <zip sha256>`, which fills in the cask, removes the old formula, runs the tap's `make check`, shows the diff, and commits (signed) and pushes the tap's `main` on confirmation. `TAP_DIR` overrides the tap checkout (default `~/repos/homebrew-tap`). If the tap step fails, the GitHub release is already out: fix `packaging/homebrew/`, merge, and rerun the printed `update-tap.sh` command.

## Rules

- The app, EventKit and FSEvents code is not even compiled in the cloud, and is not verified until it has run on the Mac; say so in PRs that touch `App/`, `RemindersStore.swift`, `Watcher.swift` or `Engine.swift`'s sync.
- Keep the app small: Time Machine-style menu items, an About window like About This Mac, a template menu bar icon. Ideas beyond that go to Ryan first.
- Keep all parsing and sync decisions in LedgerKit, with tests, and keep `RemindersStore` a thin adapter.
- Never touch a reminder whose URL isn't `ledgerdemain://item/...`. A ledger that can't be read or has no heading, or a repo that is excluded or gone, must complete nothing.
- The repo is public: never commit the names of Ryan's other repos, private paths, or text from his private ledgers and templates (in tests, docs or examples). Public repos (gtok, homebrew-tap, stagehand) are fine.
- A reminder's key (`<project>/<ID>`, or `<project>/#<hash of project and title>`) is its identity. Changing how keys are built orphans every existing reminder; treat it as a breaking change and ask Ryan.
- Format changes start in Ryan's ledger template (owned by his Claude workflow management project), then land in `docs/format.md` and the parser.
- Ideas beyond the ask are proposed to Ryan, never added on their own.

## Merging

- Ryan merges with `prmerge ledgerdemain <N>` (a squash commit signed by his key). Never merge on the forge.
