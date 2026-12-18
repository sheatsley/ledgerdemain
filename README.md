# Ledgerdemain

A small macOS menu bar app that keeps the Gitea issues waiting on you in Reminders.

Ledgerdemain asks your Gitea server for the open issues with a label you choose, such as `waiting-on-me`, in every repo you can see. Each becomes a reminder in one Reminders list, `ledgerdemain`, titled `<repo>: <issue title>`, with a link to the issue in its notes. When the issue is closed or loses the label, its reminder is completed.

## Install

Apple silicon, macOS 14 or later.

```sh
brew install --cask sheatsley/tap/ledgerdemain
```

In a Brewfile: `cask "sheatsley/tap/ledgerdemain"`. The cask installs `Ledgerdemain.app` and links the `ledgerdemain` command.

Ledgerdemain isn't notarized, so macOS blocks it the first time it opens. Allow it under **System Settings > Privacy & Security > Open Anyway**.

To build from source instead (needs the Xcode Command Line Tools), run `make build` and copy `build/Ledgerdemain.app` to `/Applications`.

## Set up

1. Copy [config.example.toml](config.example.toml) to `~/.config/ledgerdemain/config.toml` and set `server` to your Gitea server's address and `label` to the label that marks an issue as waiting on you. Your Mac must trust the server's certificate.

2. In Gitea, under **Settings > Applications**, generate a token for all repositories (public, private and limited) with one permission, **issue: Read**. Store it in the keychain; it is checked first:

   ```sh
   ledgerdemain token
   ```

3. See what Ledgerdemain finds, and preview the first sync:

   ```sh
   ledgerdemain show
   ledgerdemain sync --dry-run
   ```

4. Open the app, and allow access to Reminders and to the local network when asked:

   ```sh
   open -a Ledgerdemain
   ```

   If no prompt appears, allow Ledgerdemain in **System Settings > Privacy & Security**, under **Reminders** and **Local Network**.

5. Turn on **Open at Login** in its menu.

The app syncs when it opens and every 5 minutes. Its menu shows how many issues are waiting and when it last synced, with **Sync Now** and **Open Reminders**. If a sync fails, hold the pointer over **Sync failed** for the reason. Its log is at `~/Library/Logs/Ledgerdemain/ledgerdemain.log`.

After an update, macOS asks whether Ledgerdemain may use its token, because each version counts as a new app without a Developer ID signature. Choose **Always Allow**. If you choose **Deny**, the app doesn't ask again until you choose **Sync Now** or reopen it.

### Moving from 0.2

Versions before 0.3 read `ledger.md` files in your repos. Replace `roots` in the config file with `server` and `label`, and store a token. The first sync completes the reminders made from ledgers and creates new ones from the issues, including for issues whose old reminder you had already completed.

## Command line

```
ledgerdemain token           # check a Gitea token and store it in the keychain
ledgerdemain status          # version, settings, Reminders access, last sync, issues per repo
ledgerdemain show            # every waiting issue
ledgerdemain sync            # update Reminders to match the issues
ledgerdemain sync --dry-run  # print what sync would change
```

Run from a terminal, `sync` uses the terminal app's Reminders access, not the app's.

## Settings

`~/.config/ledgerdemain/config.toml`:

```toml
server = "https://gitea.example.com"  # your Gitea server (required)
label = "waiting-on-me"               # sync open issues with this label (required)
exclude = ["sandbox"]                 # repos to skip, as "repo" or "owner/repo"
list = "ledgerdemain"                 # the Reminders list
```

`--config PATH` or `$LEDGERDEMAIN_CONFIG` reads another file (the app reads only the default path). Changes apply at the next sync.

## How it syncs

- A reminder belongs to ledgerdemain when its URL is `ledgerdemain://item/<server>/<owner>/<repo>/<number>`. Other reminders are never touched, and moving a reminder to another list is fine.
- The issue's other labels are added to the reminder's notes as hashtags (`#decide`). Other apps can't set Reminders' own tags or sections.
- Completing a reminder yourself is respected: it stays completed while the issue is still waiting. It doesn't close the issue; Ledgerdemain only reads from Gitea.
- When an issue stops waiting, its reminder's notes get the line "No longer waiting on you." If the issue is reopened or labeled again, the reminder comes back.
- A reminder is completed only after Ledgerdemain has looked at that issue and found it closed, unlabeled or moved. If the server can't be reached, the token is refused, or an issue or repo can't be found, reminders are left as they are. So are those of excluded repos and of another server, if you change `server`. Changing `label` completes the reminders of issues without the new one.

## Uninstall

`brew uninstall --cask --zap ledgerdemain` also removes the settings and logs. The token stays in the keychain; remove it with `security delete-generic-password -s me.sheatsley.ledgerdemain`, and delete it in Gitea.

## License

[MIT](LICENSE)
