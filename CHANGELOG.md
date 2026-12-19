# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- New reminders go in a section for their repo, titled with the issue's title.
  EventKit can't use sections, so a helper shortcut, `Ledgerdemain Helper v1`,
  creates them. The app offers to add it once when Shortcuts doesn't have it,
  and then its menu has **Add Section Helper Shortcut…** while it is missing.
  Without it, or when it fails, reminders go in the list as before.
  Reminders made before stay where they are. `ledgerdemain status` shows
  whether the helper is there.

### Changed

- The app is signed with a self-signed certificate instead of ad hoc, so an
  update keeps Reminders access and the sign-ins. The update to this version
  asks for both one last time.

## [0.4.0] - 2026-12-18

### Added

- A settings window, which opens the first time and from the menu, sets up
  where to read issues from: GitHub, with Sign In with GitHub, and Gitea
  servers, with a token. Each source has its own label.
- `ledgerdemain token` stores a Gitea token, and `ledgerdemain sign-in` signs in
  to GitHub, from a terminal.
- A reminder comes back when its issue is reopened or labeled again.

### Changed

- Ledgerdemain now reads the open issues with a chosen label instead of
  `ledger.md` files. Each reminder links to its issue. The first sync completes
  the reminders made from ledgers and creates new ones from the issues.
- Syncs every 5 minutes instead of every 15.

### Removed

- Reading `ledger.md` files, and the `roots` setting.

## [0.2.0] - 2026-12-17

### Added

- Ledgerdemain is now a menu bar app. Its menu shows how many items are
  waiting on you, the last sync and any skipped ledgers, with Sync Now, Open
  Reminders, Open at Login and an About window. It syncs at launch, when a
  ledger changes and every 15 minutes, as `ledgerdemain watch` did.

### Changed

- Installed as a Homebrew cask (`brew install --cask sheatsley/tap/ledgerdemain`)
  instead of a formula. The cask also links the `ledgerdemain` command.
- Requires macOS 14 or later.

### Removed

- The `watch` command and the `brew services` service; the app replaces them.
  Stop and uninstall the formula before installing the cask (see the README).

## [0.1.0] - 2026-12-11

### Added

- First release: `status`, `show`, `sync` and `watch`, installed from
  `sheatsley/tap` as a formula with a `brew services` service.

[Unreleased]: https://github.com/sheatsley/ledgerdemain/compare/v0.4.0...HEAD
[0.4.0]: https://github.com/sheatsley/ledgerdemain/compare/v0.2.0...v0.4.0
[0.2.0]: https://github.com/sheatsley/ledgerdemain/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/sheatsley/ledgerdemain/releases/tag/v0.1.0
