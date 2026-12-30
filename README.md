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

To build from source instead (needs the Xcode Command Line Tools), run `make build` and copy `build/Ledgerdemain.app` to `/Applications`. That signs it ad hoc; [docs/signing.md](docs/signing.md) explains the certificate releases are signed with.

## Set up

1. Open Ledgerdemain. Its settings window opens the first time. Add where to read issues from, with the label that marks an issue as waiting on you:

   - **GitHub:** choose **Sign In with GitHub**. Ledgerdemain copies a short code and opens GitHub, where you enter it and authorize the app. Then [install the Ledgerdemain GitHub App](https://github.com/apps/ledgerdemain-reminders/installations/new) (the window links to it too) on your account and on each organization whose issues it should read. The app may only read issues.
   - **Gitea:** enter the server's address. Under **Make a Token…**, generate a token for all repositories with two permissions, **issue: Read** and **user: Read**, and paste it. Your Mac must trust the server's certificate.

   Ledgerdemain checks each source before it adds it and shows how many issues it found. The sign-ins are kept in your login keychain. **Edit** changes a source's label, or a Gitea source's server and token; leave the token empty to keep the one you have. A new server needs its own token.

2. Allow access to Reminders when asked, and to the local network if a Gitea server is on yours. If no prompt appears, allow Ledgerdemain in **System Settings > Privacy & Security**, under **Reminders** and **Local Network**.

3. Turn on **Open at Login** in its menu.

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
ledgerdemain use-list        # say which list is Ledgerdemain's, when sync asks
ledgerdemain token [SERVER]  # check a Gitea token and store it in the keychain
ledgerdemain sign-in         # sign in to GitHub again, once it is set up as a source
```

Run from a terminal, `sync` uses the terminal app's Reminders access, not the app's. `token` and `sign-in` replace a stored sign-in, so they only work in a terminal, not from a script.

## Settings

The settings window writes `~/.config/ledgerdemain/config.toml`, which you can also edit (see [config.example.toml](config.example.toml)). The window rewrites the file, without your comments.

```toml
list = "ledgerdemain"                  # the Reminders list

[[source]]
service = "gitea"                      # "gitea" or "github"
server = "https://gitea.example.com"   # Gitea only
label = "waiting-on-me"                # sync open issues with this label
owners = ["me", "my-org"]              # Gitea only: read just these users' and organizations' repos
exclude = ["sandbox"]                  # repos to skip, as "repo" or "owner/repo"
```

The app and the command always read this file, in your home folder, whatever `$LEDGERDEMAIN_CONFIG` or `$XDG_CONFIG_HOME` say. Changes apply at the next sync.

Without `owners`, a Gitea source reads every repo the token can see, and that includes the public repos of everyone on the server. On a server that others use too, list the owners whose issues you want. It's set only in the file; the settings window keeps it, and doesn't move a source that has it to another server. Ledgerdemain remembers each owner's account in `~/.local/state/ledgerdemain/owners.json`, and stops reading the source if a name passes to another account.

## How it syncs

- Ledgerdemain makes its own list, remembers it in `~/.local/state/ledgerdemain/reminders.json`, and manages only the reminders in it. Each one's URL is `ledgerdemain://item/<server>/<owner>/<repo>/<number>`, such as `github.com/octo/app/12`. Other reminders are never touched, whatever their URL. If Reminders already has a list with that name, as on a new Mac with the same iCloud account, the sync stops and asks: run `ledgerdemain use-list` if the list is Ledgerdemain's, or else rename it or set another name with `list`. Don't move a reminder to another list: Ledgerdemain makes a new one and no longer updates the old one. Moving it to another section lasts until the next sync.
- Each reminder goes in a section named after its repo, titled with the issue's title. Sections are in alphabetical order. The list mirrors the issues: a reminder moved to another section, or out of one, goes back at the next sync, and so does the order of the sections. Sections use Apple's private ReminderKit framework, which a macOS update can change; then reminders stay outside sections, titled `<repo>: <issue title>`. See [docs/sections.md](docs/sections.md).
- The issue's other labels are added to the reminder's notes as hashtags (`#decide`). Other apps can't set Reminders' own tags.
- Completing a reminder yourself is respected: it stays completed while the issue is still waiting. It doesn't close the issue; Ledgerdemain only reads.
- When an issue stops waiting, its reminder's notes get the line "No longer waiting on you." If the issue is reopened or labeled again, the reminder comes back.
- A reminder is completed only after Ledgerdemain has looked at that issue and found it closed, unlabeled or moved. If the server can't be reached, the token is refused, or an issue or repo can't be found, reminders are left as they are. So are those of excluded repos and of a source you remove. Changing a source's label completes the reminders of issues without the new one.

## Uninstall

`brew uninstall --cask --zap ledgerdemain` also removes the settings and logs. Remove the sources in the settings first, which deletes their sign-ins from the keychain; otherwise remove them with `security delete-generic-password -s me.sheatsley.ledgerdemain`, repeated until it finds no more. Delete Gitea tokens in Gitea, and uninstall the GitHub App on GitHub.

## License

[MIT](LICENSE)
