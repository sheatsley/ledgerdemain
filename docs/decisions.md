# Decisions

What was settled, by whom and when. Ask Ryan before reopening one of his. Open questions are issues.

- Swift on EventKit, no third-party dependencies, installed from `sheatsley/tap` with real tagged releases (`brew upgrade`, no reinstalls while testing). (Ryan, 2026-12-11)
- A local config (`~/.config/ledgerdemain/config.toml`) holds the settings. Repo names never go in this public repo. (Ryan, 2026-12-11)
- One Reminders list, `ledgerdemain`, with reminders titled `<repo>: <title>`. EventKit can't put reminders in sections, and the private ReminderKit route is fragile. (Ryan, 2026-12-11)
- A small menu bar app modeled on Stagehand, shipped as a cask from `sheatsley/tap`, with the `ledgerdemain` command (`status`, `show`, `sync`) inside it. It replaces the formula and its service from 0.2.0. Supersedes "a CLI rather than a GUI". (Ryan, 2026-12-11)
- The app's icons follow Stagehand's style: a template menu bar icon and a charcoal tile as the app icon. (Ryan, 2026-12-11)
- The icon is a checklist of two lines, the first one checked: the `checklist` SF Symbol in the menu bar, and the same motif in white on a charcoal tile as the app icon. It started as the placeholder, and Ryan preferred it to the ledger page with a green checkmark that he had picked before. (Ryan, 2026-12-17) The app icon is drawn by hand, because Apple doesn't allow SF Symbols in app icons. (Claude, 2026-12-17)
- From 0.4.0 (0.3.0 was never released), ledgerdemain reads open issues with one label per source, and nothing else: no pull requests, no `ledger.md`. One reminder per issue, with a link to it, completed when the issue closes. For Ryan that is `waiting-on-ryan` on their Gitea; once that works on the mini, the ledgers can go. (Ryan, 2026-12-16 to 2026-12-18)
- The app polls Gitea every 5 minutes. (Claude, 2026-12-17)
- The token is read-only, made by Ryan, and kept in the Mac's login keychain as an item of the app's own rather than one that the `security` tool can read without asking. The price is one keychain prompt after each update, since the app has no Developer ID signature. (Claude, 2026-12-17)
- Reminders are matched by their URL `ledgerdemain://item/<server>/<owner>/<repo>/<number>`; nothing else in Reminders is touched. The server is part of it so that more servers, and GitHub, can be added without changing it. (Ryan, 2026-12-17)
- Others use this tool too, so the server and the label are settings without a default. 0.4.0 adds a settings window that sets up where to read issues from, more than one source, and GitHub. (Ryan, 2026-12-17)
- Ledgerdemain talks to the servers itself, with its own read-only tokens, rather than through `gh` and `tea`, and doesn't offer to reuse a `gh` sign-in. Gitea takes a pasted read-only token; GitHub signs in through the device flow of a Ledgerdemain GitHub App that may only read issues, so nobody copies a GitHub token. (Ryan, 2026-12-18) `gh` needs a token that can write to private repos, `tea` keeps a pasted token as plain text, and neither saves much code. (Ryan, 2026-12-17)
- A reminder completed by hand stays completed while its issue is waiting. (Claude, 2026-12-11) One whose issue ended is marked in its notes, so it can be reopened if the issue comes back. (Claude, 2026-12-17)
- A reminder is completed only after a lookup of its own issue says it is closed, unlabeled or moved, never because a search didn't return it: Gitea answers a token with less access with a shorter list, not an error. (Claude, 2026-12-17)
- Reminders access comes from the parent app when run from a terminal (Terminal) or Claude Code (refused); the menu bar app asks for itself. (Claude, 2026-12-11)
- MIT license, like gtok. (Claude, 2026-12-11)
- The GitHub App's user tokens expire after 8 hours, as GitHub recommends; Ledgerdemain renews them with the refresh token, which the device flow allows without a client secret. The client ID is public and in the code. (Claude, 2026-12-18)
- The settings window owns the config file and rewrites it. A source that can't be read doesn't stop the others and completes nothing; the reminders of a removed source are left as they are. (Claude, 2026-12-18)
