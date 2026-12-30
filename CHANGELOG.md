# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed

- The settings window doesn't move a Gitea source with `owners` to another
  server, where the same names can be other people. It says what to do instead.

## [0.6.0] - 2026-12-30

### Added

- `owners` in the settings file limits a Gitea source to the repos of the users
  and organizations you name. Set it on a server that others use too.
  Ledgerdemain remembers their accounts, and stops reading the source if a name
  passes to another one.

### Changed

- The app and the command read only `~/.config/ledgerdemain/config.toml`.
  `--config` is gone, and `$LEDGERDEMAIN_CONFIG` and `$XDG_CONFIG_HOME` are
  ignored.
- `ledgerdemain token` and `ledgerdemain sign-in` only work in a terminal.
- Changing a Gitea source's server in the settings needs a token for the new
  server.
- A source whose sign-in the keychain won't remove stays in the settings, with
  the reason.
- A new Gitea token needs two permissions, issue: Read and user: Read. A source
  without `owners` keeps syncing with the token it has.
- **Cancel** in the settings keeps nothing of the check it stops.
- `ledgerdemain sign-in` needs GitHub to be set up as a source.
- Ledgerdemain remembers its list by its identifier, in
  `~/.local/state/ledgerdemain/reminders.json`, and manages only the reminders
  in it. One you moved to another list is no longer updated, and its issue gets
  a new reminder in the list.
- If Reminders already has a list with the configured name that Ledgerdemain
  doesn't know, the sync stops and says so. The new `ledgerdemain use-list`
  tells it that the list is its own. The first sync after this update still
  recognizes the list by its reminders.

## [0.5.0] - 2026-12-19

### Added

- Reminders go in a section for their repo, titled with the issue's title.
  EventKit can't use sections, so Ledgerdemain uses Apple's private
  ReminderKit framework for them, which a macOS update can change. The first
  sync also moves the reminders made before into their sections, and every
  sync moves a reminder that was moved to another section, or out of one,
  back to its repo's section, so the list mirrors the issues. The sections
  are kept in alphabetical order. Where ReminderKit doesn't offer what is
  needed, or a move fails, reminders stay in the list as before, titled
  `<repo>: <issue title>`.
  `ledgerdemain status` shows whether sections are available.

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

[Unreleased]: https://github.com/sheatsley/ledgerdemain/compare/v0.6.0...HEAD
[0.6.0]: https://github.com/sheatsley/ledgerdemain/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/sheatsley/ledgerdemain/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/sheatsley/ledgerdemain/compare/v0.2.0...v0.4.0
[0.2.0]: https://github.com/sheatsley/ledgerdemain/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/sheatsley/ledgerdemain/releases/tag/v0.1.0
