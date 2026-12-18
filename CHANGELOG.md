# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.3.0] - 2026-12-17

### Added

- `ledgerdemain token` checks a Gitea token and stores it in the keychain.
- A reminder comes back when its issue is reopened or labeled again.

### Changed

- Ledgerdemain now reads the open issues with a chosen label from a Gitea
  server instead of `ledger.md` files. It needs the new `server` and `label`
  settings and a read-only token (see the README).
- Each reminder links to its issue. The first sync completes the reminders made
  from ledgers and creates new ones from the issues.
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

[Unreleased]: https://github.com/sheatsley/ledgerdemain/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/sheatsley/ledgerdemain/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/sheatsley/ledgerdemain/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/sheatsley/ledgerdemain/releases/tag/v0.1.0
