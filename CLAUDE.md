# CLAUDE.md

ledgerdemain is a macOS menu bar app (`Ledgerdemain.app`) that reads the open issues with a chosen label from GitHub and Gitea servers over their APIs (for Ryan, `waiting-on-ryan` on their Gitea) and syncs them into one Reminders list (`ledgerdemain`) with EventKit, in a section per repo through Apple's private ReminderKit (`docs/sections.md`). It syncs at launch and every 5 minutes, and runs on Ryan's Mac mini, installed as a cask from `sheatsley/tap`. The same executable is the `ledgerdemain` CLI (`status`, `show`, `sync`, `use-list`, `token`, `sign-in`) when run from a terminal or with arguments; the cask links it. The structure, About window and release flow follow Ryan's Stagehand app (github.com/sheatsley/stagehand). The repo lives on Ryan's Gitea; GitHub has a public copy of `main` and the tags. User docs are in `README.md`, decisions in `docs/decisions.md`. Open work is in the Gitea issues.

## Layout

- `Sources/LedgerKit/`: the issue model, reminder keys and the `IssueSource` protocol (`Issue.swift`), HTTP and errors (`HTTP.swift`), the API clients (`Gitea.swift`, `GitHub.swift`, which also has the GitHub App's client ID and the device-flow sign-in), sources and the config file, which it also writes (`Config.swift`), the accounts of a Gitea source's owners (`OwnerAccounts.swift`), sync planning and reminder addresses (`Sync.swift`), which list and reminders are ledgerdemain's (`Ownership.swift`), which reminders to put in sections (`Sections.swift`), the menu's counts (`Summary.swift`) and the last-sync record (`State.swift`), and storing sign-ins together with the config (`SignIns.swift`). Foundation only, so it builds and tests on Linux.
- `Sources/ledgerdemain/`: `main.swift` picks app or CLI; `CLI.swift`; `Engine.swift` (sign-ins, reading every source and one sync, shared); `TokenStore.swift` (sign-ins in the keychain, one per server; on Linux `$LEDGERDEMAIN_TOKEN`, for the server in `$LEDGERDEMAIN_SERVER`); the EventKit store (`RemindersStore.swift`), macOS only.
- `Sources/ledgerdemain/App/`: the menu bar app (AppKit, SwiftUI About and settings windows (`SettingsWindow.swift`), login item, log at `~/Library/Logs/Ledgerdemain/`), compiled on macOS only. `MenuBarIcon.swift` draws the menu bar icon.
- `Sources/ReminderKitBridge/`: Objective-C, macOS only (empty elsewhere): sections through Apple's private ReminderKit, loaded with `dlopen`. `scripts/rkspike.m` tries the same calls on their own after a macOS update.
- `Resources/Info.plist`: the app's Info.plist template (Reminders and local network usage strings, `LSUIElement`); `scripts/build.sh` fills it in. `Resources/AppIcon.png` becomes the app icon; it is made from `Resources/AppIcon.svg` (edit that, then `rsvg-convert Resources/AppIcon.svg -o Resources/AppIcon.png`, from `librsvg2-bin`).
- `Tests/LedgerKitTests/`: swift-testing unit tests for LedgerKit (the Command Line Tools ship swift-testing but not XCTest).
- `docs/decisions.md`: what was settled, by whom and when.
- `packaging/homebrew/cask.rb`: the cask template; `scripts/update-tap.sh` fills it in.
- `CHANGELOG.md`: Keep a Changelog, with an `## [Unreleased]` section at the top; release notes come from it.

## Toolchain

- Swift tools 5.9, macOS 14+, Apple silicon, Xcode Command Line Tools only (no Xcode project). No third-party dependencies. Bundle ID `me.sheatsley.ledgerdemain`; releases are signed with Ryan's self-signed certificate `Ledgerdemain Self-Signed`, every other build ad hoc (`docs/signing.md`; no Developer ID, not notarized).
- Claude's VM is Debian 13 without EventKit. Swift there is Debian's `swiftlang` (6.0.3); if it's missing, `sudo apt-get install swiftlang`.

## Commands

- Test: `make test` (`scripts/test.sh`: `swift test`, plus the path of the test macros that Swift 6.4 needs on a Mac with only the Command Line Tools). Works in the VM and on the Mac.
- Check the reading: in the VM, `swift run ledgerdemain status` and `show` with `--config <file>` (Linux only; a Mac always reads `~/.config/ledgerdemain/config.toml`) and a Gitea `[[source]]` in it. They take the token from `$LEDGERDEMAIN_TOKEN` and use it only for the server in `$LEDGERDEMAIN_SERVER`; fill the token from the token file inside the command, never type or print it.

## Rules

- The app, EventKit, ReminderKit and keychain code is not even compiled in the VM, and is not verified until it has run on the Mac; say so in PRs that touch `App/`, `RemindersStore.swift`, `ReminderKitBridge`, `TokenStore.swift`, `Engine.swift`'s sync or the settings window. Nothing here can try GitHub: Claude has no GitHub sign-in.
- Keep the app small: Time Machine-style menu items, an About window like About This Mac, a template menu bar icon. Ideas beyond that go to Ryan first.
- Keep all reading and sync decisions in LedgerKit, with tests, and keep `RemindersStore` a thin adapter.
- Never touch a reminder whose URL isn't `ledgerdemain://item/...`, nor one outside Ledgerdemain's own list (`ownReminders`): the URL alone proves nothing. Lists are used by identifier, chosen by `chooseList`, never by name alone.
- Sections: only through ReminderKit's save requests, never the Reminders database; never link ReminderKit (load it, and check `LDRSections.isAvailable`); keep every open reminder in its repo's section, moving one only when it isn't there (the `<repo>: ` prefix means "not placed yet"); keep the sections in alphabetical order, saving the order only when it is out of order; never delete a section, which deletes its reminders. Every failure leaves the prefixed reminder. A server that can't be read, a token that sees less than before, or a repo that is excluded or gone must complete nothing: only a lookup of the issue itself may.
- Ledgerdemain only reads issues, and sends each sign-in nowhere but its own server (https, no redirects followed). Every change to a stored sign-in from the app goes through `SignIns`, which keeps the keychain and the config in step. Never log a token. The GitHub App asks for nothing beyond reading issues.
- Others use this tool too: nothing in the code or the README may assume Ryan's server, label or repos.
- The repo is public: never commit the names of Ryan's other repos, private paths, or text from his private issues (in tests, docs or examples). Public repos (gtok, homebrew-tap, stagehand) are fine.
- A reminder's key (`<server>/<owner>/<repo>/<issue number>`) is its identity. Changing how keys are built orphans every existing reminder; treat it as a breaking change and ask Ryan.
- Ideas beyond the ask are proposed to Ryan, never added on their own.
- No API token is needed to work on this repo: Ryan runs what needs one and returns the output.

## Ryan only

Everything here runs on the Mac mini, in `~/repos/ledgerdemain`. Claude gives the exact command and works from the output.

- Build the app: `make build` (`scripts/build.sh`: release build, bundle, Info.plist, ad-hoc signing) gives `build/Ledgerdemain.app`; `make run` builds and launches it. It isn't the installed app to macOS, so it asks for Reminders and the sign-ins again; never give an unmerged branch the release certificate. The only check that the macOS code compiles. Logs: `tail -f ~/Library/Logs/Ledgerdemain/ledgerdemain.log`.
- Sections: only Ryan's Mac can try them (`scripts/rkspike.m`, a sync, his iPhone). The VM's macOS sandbox has no iCloud, and its macOS 15 lacks one of the calls.
- Set up sources: the settings window, or `ledgerdemain token` (Gitea) and `ledgerdemain sign-in` (GitHub). Ryan makes the tokens; Claude never sees them.
- The GitHub App (Ledgerdemain, on Ryan's GitHub account): its settings and installations.
- Sync from a terminal: `swift run ledgerdemain sync [--dry-run]`. Uses the terminal app's Reminders access; only Ryan can answer that prompt.
- Try the app: the menu, its own Reminders prompt, Open at Login and syncing can't be tested anywhere else.
- Release: Claude's pull request moves `[Unreleased]` in `CHANGELOG.md` to `[X.Y.Z] - YYYY-MM-DD`; once it's merged, `gtok github make release VERSION=X.Y.Z` (`gh` needs the GitHub token). It tests, builds, zips, makes a signed `vX.Y.Z` tag and pushes it to Gitea, waits until Gitea has passed it on to GitHub, publishes the GitHub release with the changelog section as notes, then runs `scripts/update-tap.sh X.Y.Z <zip sha256>`, which fills in the cask, removes the old formula, runs the tap's `make check`, shows the diff, and on confirmation pushes a signed commit to `refs/for/main/ledgerdemain-X.Y.Z`, which opens a pull request in the tap. Gitea merges it by itself once the security review passes (only while its merger covers the tap); the script waits up to 20 minutes until GitHub's copy has it. `TAP_DIR` overrides the tap checkout (default `~/repos/homebrew-tap`). If the tap step fails, the GitHub release is already out: fix `packaging/homebrew/`, merge, and rerun the printed `update-tap.sh` command, which updates the pull request if it is still open.

## Merging

- Ryan merges with `prmerge ledgerdemain <N>` (a squash commit signed by his key). Never merge in Gitea or on GitHub.
