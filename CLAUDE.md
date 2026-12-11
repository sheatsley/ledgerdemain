# CLAUDE.md

ledgerdemain is a macOS command-line tool that scans `~/repos/*/ledger.md`, reads each ledger's `## Waiting on Ryan` section, and syncs it into one Reminders list (`ledgerdemain`) with EventKit. It runs on Ryan's Mac mini as a Homebrew service (`ledgerdemain watch`: FSEvents plus a 15-minute backstop), installed from `sheatsley/tap`. The repo is public. Cloned at `~/repos/ledgerdemain`. User docs are in `README.md`, the ledger format in `docs/format.md`. Open TODOs and decisions are in `ledger.md`.

## Layout

- `Sources/LedgerKit/`: ledger parsing (`Ledger.swift`), the optional config file (`Config.swift`), scanning and reading ledgers (`Load.swift`), sync planning (`Sync.swift`) and the last-sync record (`State.swift`). Foundation only, so it builds and tests on Linux.
- `Sources/ledgerdemain/`: the CLI (`main.swift`), the EventKit store (`RemindersStore.swift`) and the FSEvents watcher (`Watcher.swift`); the last two are macOS only. `Info.plist` is embedded in the binary for the Reminders permission prompt.
- `Tests/LedgerKitTests/`: swift-testing unit tests for LedgerKit (the Command Line Tools ship swift-testing but not XCTest).
- `docs/format.md`: the ledger format. Its rules match Ryan's private ledger template; keep its examples generic.
- `packaging/homebrew/ledgerdemain.rb`: the formula template; `scripts/update-tap.sh` fills it in.

## Toolchain

- Swift tools 5.9, macOS 13+, Xcode Command Line Tools only (no Xcode). No third-party dependencies.
- In the cloud there is no Swift toolchain on the host; use the `swift:6.0-noble` Docker image (see Commands).

## Commands

- Test: `swift test`. Safe anywhere. In the cloud: `docker run --rm -v "$PWD":/src -w /src swift:6.0-noble swift test` (start `dockerd` first if `docker info` fails).
- Check ledgers: `swift run ledgerdemain status` and `show` (add `--config <file>` with `roots = [...]` to scan test folders). Work on Linux too.
- Sync: `swift run ledgerdemain sync [--dry-run]` and `watch`. macOS only; need Reminders access.
- Build: `scripts/build.sh` (release build plus ad-hoc signing with identifier `me.sheatsley.ledgerdemain`; prints the binary path last). Mac only.
- Release to the tap: bump `version` in `Sources/ledgerdemain/main.swift`, push a signed `vX.Y.Z` tag, then `scripts/update-tap.sh` on the Mac. It verifies the tag and GitHub's tarball, fills in the formula, runs the tap's `make check`, shows the diff, then commits (signed) and pushes to the tap's `main` on confirmation. `TAP_DIR` overrides the tap checkout (default `~/repos/homebrew-tap`).

## Rules

- EventKit and FSEvents code is not even compiled in the cloud, and is not verified until it has run on the Mac; say so in PRs that touch `RemindersStore.swift`, `Watcher.swift` or the `watch` command.
- Keep all parsing and sync decisions in LedgerKit, with tests, and keep `RemindersStore` a thin adapter.
- Never touch a reminder whose URL isn't `ledgerdemain://item/...`. A ledger that can't be read or has no heading, or a repo that is excluded or gone, must complete nothing.
- The repo is public: never commit the names of Ryan's other repos, private paths, or text from his private ledgers and templates (in tests, docs or examples). Public repos (gtok, homebrew-tap, stagehand) are fine.
- A reminder's key (`<project>/<ID>`, or `<project>/#<hash of project and title>`) is its identity. Changing how keys are built orphans every existing reminder; treat it as a breaking change and ask Ryan.
- Format changes start in Ryan's ledger template (owned by his Claude workflow management project), then land in `docs/format.md` and the parser.
- Ideas beyond the ask are proposed to Ryan, never added on their own.

## Merging

- Ryan merges with `prmerge ledgerdemain <N>` (a squash commit signed by his key). Never merge on the forge.
