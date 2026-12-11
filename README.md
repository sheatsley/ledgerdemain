# ledgerdemain

A small macOS command-line tool that keeps the items waiting on you in your projects' `ledger.md` files in Reminders.

ledgerdemain scans `~/repos/*/ledger.md` and reads each ledger's `## Waiting on Ryan` section (format: [docs/format.md](docs/format.md)). Every open item becomes a reminder in one Reminders list, `ledgerdemain`, titled `<repo>: <item>`, so each repo's items sort together. When an item is checked off or removed from its ledger, its reminder is completed.

## Install

Apple silicon, macOS 13 or later.

```sh
brew install sheatsley/tap/ledgerdemain
```

To build from source instead (needs the Xcode Command Line Tools), run `scripts/build.sh` and copy the binary it prints to a folder on your `PATH`.

## Set up

1. Check what ledgerdemain finds. `status` lists each ledger with its open items or the reason it is skipped, such as a missing heading. `show` prints every item.

   ```sh
   ledgerdemain status
   ledgerdemain show
   ```

2. Preview the first sync, then start the background service:

   ```sh
   ledgerdemain sync --dry-run
   brew services start ledgerdemain
   ```

   The first sync asks for access to Reminders. If no prompt appears, allow `ledgerdemain` in **System Settings > Privacy & Security > Reminders**. The service log is at `$(brew --prefix)/var/log/ledgerdemain.log`.

The service runs `ledgerdemain watch`. It syncs when it starts, within a few seconds of a ledger changing on disk, and every 15 minutes.

## Usage

```
ledgerdemain status          # version, settings, Reminders access, last sync, ledgers found
ledgerdemain show            # every open item and any warnings
ledgerdemain sync            # update Reminders to match the ledgers
ledgerdemain sync --dry-run  # print what sync would change
ledgerdemain watch           # sync on start, on ledger changes and every 15 minutes
```

## Settings

Settings are optional. To change them, copy [config.example.toml](config.example.toml) to `~/.config/ledgerdemain/config.toml`:

```toml
roots = ["~/repos"]          # folders whose subfolders are scanned for ledger.md
exclude = ["sandbox"]        # repo folders to skip
list = "ledgerdemain"        # the Reminders list
```

`--config PATH` or `$LEDGERDEMAIN_CONFIG` reads another file. `watch` reads `roots` when it starts, so run `brew services restart ledgerdemain` after changing them.

## How it syncs

- A reminder belongs to ledgerdemain when its URL is `ledgerdemain://item/<repo>/<id>`. Other reminders are never touched, and moving a reminder to another list is fine.
- An item with an ID such as `O-25` keeps its reminder when its title is reworded. An item without one is identified by its title, so rewording it completes the old reminder and creates a new one.
- A `### Check`-style sub-heading is added to the reminder's notes as a hashtag (`#Check`). Other apps can't set Reminders' own tags or sections.
- Completing a reminder yourself is respected: it stays completed while the item is still open in the ledger.
- A ledger that can't be read or has no `## Waiting on Ryan` heading is skipped, and its reminders are left as they are. So are the reminders of a repo that is excluded or no longer found.
- ledgerdemain reads the files on disk, so changes made elsewhere appear after you pull them.

## License

[MIT](LICENSE)
