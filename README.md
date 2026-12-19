<p align="center"><img src="Resources/AppIcon.png" width="128" alt="Ledgerdemain icon: a checklist on a charcoal tile"></p>

# Ledgerdemain

A small macOS menu bar app that keeps the issues waiting on you in Reminders.

Ledgerdemain reads the open issues with a label you choose, such as `waiting-on-me`, from GitHub and from Gitea servers. Each becomes a reminder in one Reminders list, `ledgerdemain`, in a section for its repo, with a link to the issue in its notes. When the issue is closed or loses the label, its reminder is completed. Ledgerdemain only reads; it never changes an issue.

<p align="center">
  <img src="docs/images/menu.png" alt="Ledgerdemain's menu in the macOS menu bar" width="300">
  &nbsp;&nbsp;
  <img src="docs/images/about.png" alt="Ledgerdemain's About window" width="240">
</p>

## Install

Apple silicon, macOS 14 or later.

```sh
brew install --cask sheatsley/tap/ledgerdemain
```

In a Brewfile: `cask "sheatsley/tap/ledgerdemain"`. The cask installs `Ledgerdemain.app` and links the `ledgerdemain` command.

Ledgerdemain isn't notarized, so macOS blocks it the first time it opens. Allow it under **System Settings > Privacy & Security > Open Anyway**.

To build from source instead (needs the Xcode Command Line Tools), run `make build SIGN_IDENTITY=-` and copy `build/Ledgerdemain.app` to `/Applications`. That signs it ad hoc; [docs/signing.md](docs/signing.md) explains the certificate releases are signed with.

## Set up

1. Open Ledgerdemain. Its settings window opens the first time. Add where to read issues from, with the label that marks an issue as waiting on you:

   - **GitHub:** choose **Sign In with GitHub**. Ledgerdemain copies a short code and opens GitHub, where you enter it and authorize the app. Then [install the Ledgerdemain GitHub App](https://github.com/apps/ledgerdemain-reminders/installations/new) (the window links to it too) on your account and on each organization whose issues it should read. The app may only read issues.
   - **Gitea:** enter the server's address. Under **Make a Token…**, generate a token for all repositories with one permission, **issue: Read**, and paste it. Your Mac must trust the server's certificate.

   Ledgerdemain checks each source before it adds it and shows how many issues it found. The sign-ins are kept in your login keychain. **Edit** changes a source's label, or a Gitea source's server and token; leave the token empty to keep the one you have.

2. Allow access to Reminders when asked, and to the local network if a Gitea server is on yours. If no prompt appears, allow Ledgerdemain in **System Settings > Privacy & Security**, under **Reminders** and **Local Network**.

3. To put reminders in a section for each repo, add the helper shortcut: Ledgerdemain opens it in Shortcuts once when Shortcuts doesn't have it, and its menu has **Add Section Helper Shortcut…** until you add it. Choose **Add Shortcut**, and the first time it runs, **Always Allow** so it may use Reminders. Without it, reminders go in the list without sections, titled `<repo>: <issue title>`. See [docs/sections.md](docs/sections.md).

4. Turn on **Open at Login** in its menu.

The app syncs when it opens and every 5 minutes. Its menu shows how many issues are waiting and when it last synced, with **Sync Now**, **Open Reminders** and **Settings…**. If a sync fails, hold the pointer over **Sync failed** for the reason; a source that can't be read doesn't stop the others. Its log is at `~/Library/Logs/Ledgerdemain/ledgerdemain.log`.

From 0.5, every version is signed with the same certificate, so updates keep Reminders access and the sign-ins. The update from 0.4 asks once more: macOS asks whether Ledgerdemain may use its sign-ins (choose **Always Allow**) and for Reminders access. If you choose **Deny** for the sign-ins, the app doesn't ask again until you choose **Sync Now** or reopen it.

### Moving from 0.2

Versions before 0.4 read `ledger.md` files in your repos. Open the settings and add a source; the old `roots` setting is gone. The first sync completes the reminders made from ledgers and creates new ones from the issues, including for issues whose old reminder you had already completed.

## Command line

```
ledgerdemain status          # version, sources, Reminders access, sections, last sync, issues per repo
ledgerdemain show            # every waiting issue
ledgerdemain sync            # update Reminders to match the issues
ledgerdemain sync --dry-run  # print what sync would change
ledgerdemain token [SERVER]  # check a Gitea token and store it in the keychain
ledgerdemain sign-in         # sign in to GitHub and store the sign-in in the keychain
```

Run from a terminal, `sync` uses the terminal app's Reminders access, not the app's.

## Settings

The settings window writes `~/.config/ledgerdemain/config.toml`, which you can also edit (see [config.example.toml](config.example.toml)). The window rewrites the file, without your comments.

```toml
list = "ledgerdemain"                  # the Reminders list

[[source]]
service = "gitea"                      # "gitea" or "github"
server = "https://gitea.example.com"   # Gitea only
label = "waiting-on-me"                # sync open issues with this label
exclude = ["sandbox"]                  # repos to skip, as "repo" or "owner/repo"
```

`--config PATH` or `$LEDGERDEMAIN_CONFIG` reads another file (the app reads only the default path). Changes apply at the next sync.

## How it syncs

- A reminder belongs to ledgerdemain when its URL is `ledgerdemain://item/<server>/<owner>/<repo>/<number>`, such as `github.com/octo/app/12`. Other reminders are never touched, and moving a reminder to another list or section is fine. The helper shortcut can't set that URL, so it puts the address in the notes' last line, and Ledgerdemain moves it to the URL right after.
- New reminders go in a section named after their repo, titled with the issue's title, when the helper shortcut is there (see [docs/sections.md](docs/sections.md)). Reminders made before stay where they are; drag them into their section, or delete them and the next sync makes them again in it.
- The issue's other labels are added to the reminder's notes as hashtags (`#decide`). Other apps can't set Reminders' own tags.
- Completing a reminder yourself is respected: it stays completed while the issue is still waiting. It doesn't close the issue; Ledgerdemain only reads.
- When an issue stops waiting, its reminder's notes get the line "No longer waiting on you." If the issue is reopened or labeled again, the reminder comes back.
- A reminder is completed only after Ledgerdemain has looked at that issue and found it closed, unlabeled or moved. If the server can't be reached, the token is refused, or an issue or repo can't be found, reminders are left as they are. So are those of excluded repos and of a source you remove. Changing a source's label completes the reminders of issues without the new one.

## Uninstall

`brew uninstall --cask --zap ledgerdemain` also removes the settings and logs. Remove the sources in the settings first, which deletes their sign-ins from the keychain; otherwise remove them with `security delete-generic-password -s me.sheatsley.ledgerdemain`, once for each source. Delete Gitea tokens in Gitea, and uninstall the GitHub App on GitHub.

## License

[MIT](LICENSE)
