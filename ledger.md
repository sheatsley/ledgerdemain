# Ledger

Open work is in the [issues](https://gitea.lan:3000/sheatsley/ledgerdemain/issues) on Ryan's Gitea, and decisions are in [docs/decisions.md](docs/decisions.md). This file only repeats the open `waiting-on-ryan` issues, because ledgerdemain itself reads nothing else yet (format: [docs/format.md](docs/format.md)). It goes once ledgerdemain reads issues. Next ID: L-6.

## Waiting on Ryan

### Do
- [ ] L-2 Build and try the menu bar app on the mini
  https://gitea.lan:3000/sheatsley/ledgerdemain/issues/2
  The issue has the commands. Stop the old service first, so two syncers don't run at once.
- [ ] L-3 Release 0.2.0 as a cask and move the mini over
  https://gitea.lan:3000/sheatsley/ledgerdemain/issues/3
  After L-2. The issue has the steps, with the Brewfile change.

### Decide
- [ ] L-1 Pick the menu bar icon and app icon
  https://gitea.lan:3000/sheatsley/ledgerdemain/issues/1
  Recommended: A, a ledger page with a green checkmark.
- [ ] L-4 Should ledgerdemain read issues instead of ledger.md?
  https://gitea.lan:3000/sheatsley/ledgerdemain/issues/4
  Recommended: yes, after 0.2.0. It needs a read-only Gitea token on the mini, for the app itself.
- [ ] L-5 Extras for the menu: item count, items per repository
  https://gitea.lan:3000/sheatsley/ledgerdemain/issues/5
  Recommended: decide after using 0.2.0 for a while.
