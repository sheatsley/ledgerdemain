# CLAUDE.md

ledgerdemain is a macOS command-line tool that scans `~/repos/*/ledger.md`, reads each ledger's `## Waiting on Ryan` section, and syncs it into one Reminders list (`ledgerdemain`) with EventKit. It runs on Ryan's Mac mini as a Homebrew service (`ledgerdemain watch`: FSEvents plus a 15-minute backstop), installed from `sheatsley/tap`. The repo lives on Ryan's Gitea; GitHub has a public copy of `main` and the tags. User docs are in `README.md`, the ledger format in `docs/format.md`, decisions in `docs/decisions.md`. Open work is in the Gitea issues; `ledger.md` only repeats the ones waiting on Ryan. A menu bar app that replaces the service from 0.2.0 is in an open pull request, not on `main`.

## Layout

- `Sources/LedgerKit/`: ledger parsing (`Ledger.swift`), the optional config file (`Config.swift`), scanning and reading ledgers (`Load.swift`), sync planning (`Sync.swift`) and the last-sync record (`State.swift`). Foundation only, so it builds and tests on Linux.
- `Sources/ledgerdemain/`: the CLI (`main.swift`), the EventKit store (`RemindersStore.swift`) and the FSEvents watcher (`Watcher.swift`); the last two are macOS only. `Info.plist` is embedded in the binary for the Reminders permission prompt.
- `Tests/LedgerKitTests/`: swift-testing unit tests for LedgerKit (the Command Line Tools ship swift-testing but not XCTest).
- `docs/format.md`: the ledger format as the parser reads it. Ryan's ledger template is stricter (checkboxes only, ID required). Keep its examples generic.
- `docs/decisions.md`: what was settled, by whom and when.
- `packaging/homebrew/ledgerdemain.rb`: the formula template; `scripts/update-tap.sh` fills it in.

## Toolchain

- Swift tools 5.9, macOS 13+, Xcode Command Line Tools only (no Xcode). No third-party dependencies.
- Claude's VM is Debian 13 without EventKit. Swift there is Debian's `swiftlang` (6.0.3); if it's missing, `sudo apt-get install swiftlang`.

## Commands

- Test: `swift test`. Works in the VM and on the Mac.
- Check ledgers: `swift run ledgerdemain status` and `show` (add `--config <file>` with `roots = [...]` to scan test folders). Work in the VM too, where they read the VM's clones.

## Rules

- EventKit and FSEvents code is not even compiled in the VM, and is not verified until it has run on the Mac; say so in PRs that touch `RemindersStore.swift`, `Watcher.swift` or the `watch` command.
- Keep all parsing and sync decisions in LedgerKit, with tests, and keep `RemindersStore` a thin adapter.
- Never touch a reminder whose URL isn't `ledgerdemain://item/...`. A ledger that can't be read or has no heading, or a repo that is excluded or gone, must complete nothing.
- The repo is public: never commit the names of Ryan's other repos, private paths, or text from his private ledgers and templates (in tests, docs or examples). Public repos (gtok, homebrew-tap, stagehand) are fine.
- A reminder's key (`<project>/<ID>`, or `<project>/#<hash of project and title>`) is its identity. Changing how keys are built orphans every existing reminder; treat it as a breaking change and ask Ryan.
- Format changes start in Ryan's ledger template (owned by his workflow project), then land in `docs/format.md` and the parser.
- Ideas beyond the ask are proposed to Ryan, never added on their own.
- No API token is needed to work on this repo: Ryan runs what needs one and returns the output.

## Ryan only

Everything here runs on the Mac mini, in `~/repos/ledgerdemain`. Claude gives the exact command and works from the output.

- Build: `scripts/build.sh` (release build plus ad-hoc signing with identifier `me.sheatsley.ledgerdemain`; prints the binary path last). The only check that the macOS code compiles.
- Sync: `swift run ledgerdemain sync --dry-run`, then `sync` or `watch`. Needs Reminders access, which macOS gives to the terminal app; only Ryan can answer that prompt.
- Try the menu bar app from its pull request's branch: the menu, the Reminders prompt, Open at Login and syncing can't be tested anywhere else.
- The installed copy: `brew upgrade`, `brew services restart ledgerdemain`, and the log at `$(brew --prefix)/var/log/ledgerdemain.log`.
- Release to the tap: merge a pull request that bumps `version` in `Sources/ledgerdemain/main.swift`, then `git tag -s vX.Y.Z -m "ledgerdemain X.Y.Z" && git push origin vX.Y.Z`. Gitea passes the tag on to GitHub within seconds. Then `scripts/update-tap.sh`: it verifies the tag and GitHub's tarball, fills in the formula, runs the tap's `make check`, shows the diff, then commits (signed) and pushes to the tap's `main` on confirmation. `TAP_DIR` overrides the tap checkout (default `~/repos/homebrew-tap`).

## Merging

- Ryan merges with `prmerge ledgerdemain <N>` (a squash commit signed by his key). Never merge in Gitea or on GitHub.
