# Ledger

Open work and decisions for this repo. Kept in sync with the Reminders project ledger. Updated 2026-12-11.

## Waiting on Ryan

- [ ] D-1 Pick the menu bar icon and app icon
  Options in the project thread, in Stagehand's icon style. The app ships with placeholders until then.
- [ ] M-1 Build and try the menu bar app on the mini (PR #7)
  `make run` from the branch. Before that, `brew services stop ledgerdemain`, so two syncers don't run at once.
- [ ] R-1 Release 0.2.0 as a cask, then move the mini over
  Date the changelog section, merge, `make release VERSION=0.2.0`.
  Then: `brew services stop ledgerdemain && brew uninstall --formula ledgerdemain && brew install --cask sheatsley/tap/ledgerdemain`.
  Brewfile: `brew "sheatsley/tap/ledgerdemain"` becomes `cask "sheatsley/tap/ledgerdemain"`. Turn on Open at Login.

## Open TODOs

- After 0.2.0 is in the tap: a homebrew-tap PR so its README and CLAUDE.md describe ledgerdemain as a cask, not a formula with a service.

## In progress

- None.

## Undecided (don't build unasked)

- Read each repo's `origin/main:ledger.md` after a `git fetch`, so reminders don't wait for a local pull. Needs git credentials that work in the background.
- An item count beside the menu bar icon.
- A per-repo submenu listing each repo's open items.
- Real Reminders sections through Apple's private ReminderKit framework (rejected for now: can break with any macOS update).

## Done

- 2026-12-11: menu bar app (PR #7): `Ledgerdemain.app` with the CLI inside, shipped as a cask; `watch` and the brew service retired.
- 2026-12-11: the tap lists ledgerdemain in its README and CLAUDE.md (homebrew-tap PR #6).
- 2026-12-11: v0.1.0 released to `sheatsley/tap`, installed on the mini and running under `brew services`; the first sync created 42 reminders from 15 ledgers with Reminders access granted to the service.
- 2026-12-11: first Mac run: clean build, 28 tests pass, `sync --dry-run` from Terminal planned 43 reminders across 15 ledgers (PR #2 and this PR).
- 2026-12-11: first version: scanner, parser, sync, `status`/`show`/`sync`/`watch`, formula template (PR #1).

## Decisions

- Swift on EventKit, no third-party dependencies, installed from `sheatsley/tap` with real tagged releases (`brew upgrade`, no reinstalls while testing). (Ryan, 2026-12-11)
- Ledgers are found by scanning `~/repos/*/ledger.md`; an optional local config (`~/.config/ledgerdemain/config.toml`) changes the roots, excludes repos or renames the list. Repo names never go in this public repo. (Ryan, 2026-12-11)
- One Reminders list, `ledgerdemain`, with reminders titled `<repo>: <item>`. EventKit can't put reminders in sections, and the private ReminderKit route is fragile. (Ryan, 2026-12-11)
- Sync trigger: FSEvents on the scan roots plus a full sync every 15 minutes, not polling only. (Ryan, 2026-12-11) Now done by the menu bar app instead of `ledgerdemain watch` under `brew services`. (Ryan, 2026-12-11)
- A small menu bar app modeled on Stagehand, shipped as a cask from `sheatsley/tap`; the same executable is the `ledgerdemain` CLI (`status`, `show`, `sync`), linked by the cask. The formula and brew service are retired. Supersedes "a CLI rather than a GUI". (Ryan, 2026-12-11)
- Icons follow Stagehand's style: an object outline with one SF Symbol action glyph, template menu bar icon, charcoal tile app icon, one accent color. (Ryan, 2026-12-11)
- Only items under `## Waiting on Ryan` are synced, per the approved format in `docs/format.md`. (Ryan, 2026-12-11)
- Reminders are matched by their URL `ledgerdemain://item/<repo>/<ID or title hash>`; nothing else in Reminders is touched. A reminder completed by hand stays completed. A skipped, excluded or missing ledger completes nothing. (Claude, 2026-12-11)
- Items must follow the format exactly: notes on an indented line under the title, IDs with a hyphen as the format requires (`D-1`, not `D1`). Ledgers that put notes on the title line get fixed in their own repos; ledgerdemain does not truncate titles. (Ryan, 2026-12-11)
- Reminders access comes from the parent app when run from a terminal (Terminal) or Claude Code (refused); the menu bar app asks for itself. (Claude, 2026-12-11)
- MIT license, like gtok. (Claude, 2026-12-11)
