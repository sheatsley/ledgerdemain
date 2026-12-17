# Decisions

What was settled, by whom and when. Ask Ryan before reopening one of his. Open questions are issues.

- Swift on EventKit, no third-party dependencies, installed from `sheatsley/tap` with real tagged releases (`brew upgrade`, no reinstalls while testing). (Ryan, 2026-12-11)
- Ledgers are found by scanning `~/repos/*/ledger.md`; an optional local config (`~/.config/ledgerdemain/config.toml`) changes the roots, excludes repos or renames the list. Repo names never go in this public repo. (Ryan, 2026-12-11)
- One Reminders list, `ledgerdemain`, with reminders titled `<repo>: <item>`. EventKit can't put reminders in sections, and the private ReminderKit route is fragile. (Ryan, 2026-12-11)
- Sync trigger: FSEvents on the scan roots plus a full sync every 15 minutes, not polling only. In 0.1 that is `ledgerdemain watch` under `brew services`. (Ryan, 2026-12-11)
- A small menu bar app modeled on Stagehand, shipped as a cask from `sheatsley/tap`, with the `ledgerdemain` command (`status`, `show`, `sync`) inside it. It replaces the formula and its service from 0.2.0. Supersedes "a CLI rather than a GUI". (Ryan, 2026-12-11)
- The app's icons follow Stagehand's style: an object outline with one SF Symbol inside, a template menu bar icon, a charcoal tile as the app icon, one accent color. Which icon is still open. (Ryan, 2026-12-11)
- Only items under `## Waiting on Ryan` are synced, per the approved format in `docs/format.md`. (Ryan, 2026-12-11)
- Reminders are matched by their URL `ledgerdemain://item/<repo>/<ID or title hash>`; nothing else in Reminders is touched. A reminder completed by hand stays completed. A skipped, excluded or missing ledger completes nothing. (Claude, 2026-12-11)
- Items must follow the format exactly: notes on an indented line under the title, IDs with a hyphen as the format requires (`D-1`, not `D1`). Ledgers that put notes on the title line get fixed in their own repos; ledgerdemain does not truncate titles. (Ryan, 2026-12-11)
- Reminders access comes from the parent app when run from a terminal (Terminal) or Claude Code (refused); under `brew services` the binary has its own access, seen on the mini with 0.1.0. (Claude, 2026-12-11)
- MIT license, like gtok. (Claude, 2026-12-11)
