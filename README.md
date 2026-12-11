# Ledgerdemain

A small macOS menu bar app that keeps the items waiting on you in your projects' `ledger.md` files in Reminders.

Ledgerdemain scans `~/repos/*/ledger.md` and reads each ledger's `## Waiting on Ryan` section (format: [docs/format.md](docs/format.md)). Every open item becomes a reminder in one Reminders list, `ledgerdemain`, titled `<repo>: <item>`, so each repo's items sort together. When an item is checked off or removed from its ledger, its reminder is completed.

## Install

Apple silicon, macOS 14 or later.

```sh
brew install --cask sheatsley/tap/ledgerdemain
```

In a Brewfile: `cask "sheatsley/tap/ledgerdemain"`. The cask installs `Ledgerdemain.app` and links the `ledgerdemain` command.

Ledgerdemain isn't notarized, so macOS blocks it the first time it opens. Allow it under **System Settings > Privacy & Security > Open Anyway**.

To build from source instead (needs the Xcode Command Line Tools), run `make build` and copy `build/Ledgerdemain.app` to `/Applications`.

### Moving from the 0.1 formula

Version 0.1 was a formula with a `brew services` service. Remove it before installing the cask, since both provide the `ledgerdemain` command:

```sh
brew services stop ledgerdemain
brew uninstall --formula ledgerdemain
brew install --cask sheatsley/tap/ledgerdemain
```

Existing reminders carry over: the app finds them by their links, as the service did. macOS may ask for Reminders access again, this time for the app.

## Set up

1. Check what Ledgerdemain finds. `status` lists each ledger with its open items or the reason it is skipped, such as a missing heading. `show` prints every item.

   ```sh
   ledgerdemain status
   ledgerdemain show
   ```

2. Preview the first sync, then open the app and allow access to Reminders when asked:

   ```sh
   ledgerdemain sync --dry-run
   open -a Ledgerdemain
   ```

   If no prompt appears, allow Ledgerdemain in **System Settings > Privacy & Security > Reminders**.

3. Turn on **Open at Login** in its menu.

The app syncs when it opens, within a few seconds of a ledger changing on disk, and every 15 minutes. Its menu shows how many items are waiting, when it last synced and any skipped ledgers, with **Sync Now** and **Open Reminders**. Its log is at `~/Library/Logs/Ledgerdemain/ledgerdemain.log`.

## Command line

```
ledgerdemain status          # version, settings, Reminders access, last sync, ledgers found
ledgerdemain show            # every open item and any warnings
ledgerdemain sync            # update Reminders to match the ledgers
ledgerdemain sync --dry-run  # print what sync would change
```

Run from a terminal, `sync` uses the terminal app's Reminders access, not the app's.

## Settings

Settings are optional. To change them, copy [config.example.toml](config.example.toml) to `~/.config/ledgerdemain/config.toml`:

```toml
roots = ["~/repos"]          # folders whose subfolders are scanned for ledger.md
exclude = ["sandbox"]        # repo folders to skip
list = "ledgerdemain"        # the Reminders list
```

`--config PATH` or `$LEDGERDEMAIN_CONFIG` reads another file (the app reads only the default path). The app reads `roots` when it opens, so quit and reopen it after changing them.

## How it syncs

- A reminder belongs to ledgerdemain when its URL is `ledgerdemain://item/<repo>/<id>`. Other reminders are never touched, and moving a reminder to another list is fine.
- An item with an ID such as `O-25` keeps its reminder when its title is reworded. An item without one is identified by its title, so rewording it completes the old reminder and creates a new one.
- A `### Check`-style sub-heading is added to the reminder's notes as a hashtag (`#Check`). Other apps can't set Reminders' own tags or sections.
- Completing a reminder yourself is respected: it stays completed while the item is still open in the ledger.
- A ledger that can't be read or has no `## Waiting on Ryan` heading is skipped, and its reminders are left as they are. So are the reminders of a repo that is excluded or no longer found.
- ledgerdemain reads the files on disk, so changes made elsewhere appear after you pull them.

## License

[MIT](LICENSE)
