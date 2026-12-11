# Ledger

Open work and decisions for this repo. Kept in sync with the Reminders project ledger. Updated 2026-12-11.

## Waiting on Ryan

### Decide
- [ ] O-1 Sync trigger: file events plus a 15-minute backstop, or polling only
  Built as `ledgerdemain watch` (FSEvents on the scan roots, plus a full sync every 15 minutes), run by `brew services`. Polling only would drop `watch` and use `run_type :interval` in the formula. Recommendation: keep `watch`.

### Check
- [ ] O-3 Release v0.1.0 and try it on the Mac mini
  The build, tests and a dry run already pass on the mini. Fix the two ledgers that put notes on the title line first (see Decisions), then push a signed `v0.1.0` tag, run `scripts/update-tap.sh`, `brew install sheatsley/tap/ledgerdemain`, `ledgerdemain status`, `ledgerdemain sync --dry-run`, then `brew services start ledgerdemain` and allow Reminders access. Report any build errors or prompts back to the thread.

## Open TODOs

- [ ] Add ledgerdemain to the tap's README and CLAUDE.md (a PR in `sheatsley/homebrew-tap`) once the project is complete.

## In progress

- Release v0.1.0 (O-3).

## Undecided (don't build unasked)

- Read each repo's `origin/main:ledger.md` after a `git fetch`, so reminders don't wait for a local pull. Needs git credentials that work in the background.
- A menu bar app in place of, or alongside, `ledgerdemain status`.
- Real Reminders sections through Apple's private ReminderKit framework (rejected for now: can break with any macOS update).

## Done

- 2026-12-11: first Mac run: clean build, 28 tests pass, `sync --dry-run` from Terminal planned 43 reminders across 15 ledgers (PR #2 and this PR).
- 2026-12-11: first version: scanner, parser, sync, `status`/`show`/`sync`/`watch`, formula template (PR #1).

## Decisions

- Swift CLI on EventKit, no third-party dependencies, installed from `sheatsley/tap` with real tagged releases (`brew upgrade`, no reinstalls while testing). (Ryan, 2026-12-11)
- Ledgers are found by scanning `~/repos/*/ledger.md`; an optional local config (`~/.config/ledgerdemain/config.toml`) changes the roots, excludes repos or renames the list. Repo names never go in this public repo. (Ryan, 2026-12-11)
- One Reminders list, `ledgerdemain`, with reminders titled `<repo>: <item>`. EventKit can't put reminders in sections, and the private ReminderKit route is fragile. (Ryan, 2026-12-11)
- A CLI (`status`, `show`, `sync`, `watch`) rather than a GUI. (Ryan, 2026-12-11)
- Only items under `## Waiting on Ryan` are synced, per the approved format in `docs/format.md`. (Ryan, 2026-12-11)
- Reminders are matched by their URL `ledgerdemain://item/<repo>/<ID or title hash>`; nothing else in Reminders is touched. A reminder completed by hand stays completed. A skipped, excluded or missing ledger completes nothing. (Claude, 2026-12-11)
- Items must follow the format exactly: notes on an indented line under the title, IDs with a hyphen as the format requires (`D-1`, not `D1`). Ledgers that put notes on the title line get fixed in their own repos; ledgerdemain does not truncate titles. (Ryan, 2026-12-11)
- Reminders access comes from the parent app when run from a terminal (Terminal) or Claude Code (refused); under `brew services` the binary should ask for itself (not yet verified). (Claude, 2026-12-11)
- MIT license, like gtok. (Claude, 2026-12-11)
