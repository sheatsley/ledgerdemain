# Sections

Reminders can group a list's reminders in sections, but EventKit, which Ledgerdemain uses for everything else, can't see or set them. Reminders' own Shortcuts actions can. So a shortcut, the helper, creates each new reminder in its repo's section, and Ledgerdemain runs it:

```
/usr/bin/shortcuts run "Ledgerdemain Helper v1" --input-path <temporary JSON file>
```

Without the helper, or when a run fails, Ledgerdemain creates the reminder itself, as before: in the list, outside sections, titled `<repo>: <issue title>`.

## What the helper does

It gets a JSON file:

```json
{
  "list": "ledgerdemain",
  "section": "gtok",
  "title": "Pick a logo",
  "notes": "https://github.com/sheatsley/gtok/issues/3\n\n#decide\n\nledgerdemain://item/github.com/sheatsley/gtok/3",
  "url": "https://github.com/sheatsley/gtok/issues/3"
}
```

- `section` is the repo's name, and `title` the issue's title without the `<repo>: ` prefix.
- It creates the reminder in `list` with `title`, `notes` and `url`, finds the section named `section` in that list, creates it if it is missing, and moves the reminder into it. It shows nothing and asks nothing.
- The last line of `notes` is the reminder's address. The shortcut can't set the URL that EventKit reads, so the address in the notes tells Ledgerdemain which reminder the shortcut made. Ledgerdemain then gives the reminder that URL and takes the line out of its notes (it "claims" it), right after the run or at the next sync. Only a reminder in the list from the settings, without a `ledgerdemain://` URL and with such a line, is claimed.

The name has a version, `v1`. When the input changes, the name changes with it (`v2`), so an old helper never gets input it can't read.

## The reminders that are there already

EventKit can't move a reminder into a section, so the reminders made before the helper stay where they are, with their `<repo>: ` titles, and Ledgerdemain keeps updating them in that form. To move one into its section, drag it there in Reminders, or delete it: the next sync makes it again in its section. A reminder whose title doesn't start with `<repo>: ` is taken to be in its section and keeps its title without the prefix.

## Build the helper

On the Mac, in the Shortcuts app (macOS 15 names; the actions below are Reminders' own: **Create Reminder**, **Create Section** and **Move Reminders**):

1. **File > New Shortcut**, and name it exactly `Ledgerdemain Helper v1`.
2. In the shortcut's details (the ⓘ sidebar), leave **Use as Quick Action** and the rest off. At the top, set **Receive Text and Files input from Nowhere**, and **If there's no input: Stop and Respond**.
3. **Get Dictionary from** *Shortcut Input*.
4. Five **Get Dictionary Value** actions, each **Get Value for** a key **in** *Dictionary*: `list`, `section`, `title`, `notes`, `url`. Rename each output (click it, **Rename**) to `List Name`, `Section Name`, `Title`, `Notes`, `Link`.
5. **Create Reminder** (Reminders): **Title** *Title*, **Notes** *Notes*, **Target List** *List Name*, and under **Show More**, **URLs** *Link*. Leave **List Section** empty. If the editor won't take *List Name* for **Target List**, choose the `ledgerdemain` list there; the shortcut then ignores `list`.
6. **Repeat with Each** item in the *Sections* of the new reminder's list: click *Reminder* (the output of step 5), choose **List**, then on the *List* variable choose **Sections**. Inside the repeat:
   - **If** *Repeat Item*'s **Name** **is** *Section Name*:
     - **Set Variable** `Section` to *Repeat Item*.
   - **End If**.
7. After **End Repeat**: **If** *Section* **does not have any value**:
   - **Create Section** (Reminders): **Name** *Section Name*, **Parent List** the *Reminder*'s **List** (as in step 6).
   - **Set Variable** `Section` to the output of **Create Section**.
   - **End If**.
8. **Move Reminders** (Reminders): **Reminders** *Reminder*, **Position** **Bottom**, **Target Type** **Section**, **Specific Section** *Section*.
9. No **Show Result**, **Show Alert** or **Ask for Input** anywhere, so it runs unattended. A failing action makes `shortcuts run` exit 1, and Ledgerdemain falls back.

Try it from Terminal with the example above saved as `/tmp/helper.json`:

```sh
shortcuts run "Ledgerdemain Helper v1" --input-path /tmp/helper.json < /dev/null; echo "exit $?"
```

The first run asks whether the shortcut may use Reminders: choose **Always Allow**. Run it twice: the second reminder must land in the same section, not a new one. Then delete the test reminders.

## Ship it

In Shortcuts, **File > Export…** the helper to `~/Desktop/Ledgerdemain Helper v1.shortcut`. Then sign it so anyone can import it, into the repo, where the build picks it up:

```sh
shortcuts sign --mode anyone --input ~/Desktop/"Ledgerdemain Helper v1.shortcut" --output "Resources/Ledgerdemain Helper v1.shortcut"
```

The file name must stay the shortcut's name: the app looks for it, and Shortcuts names the imported shortcut after it. `scripts/build.sh` copies `Resources/*.shortcut` into the app. At launch, the app runs `shortcuts list`; if the helper is missing, it opens the bundled file once, and Shortcuts offers **Add Shortcut**. After that, while the helper is missing, the menu has **Add Section Helper Shortcut…**, which opens it again. A new helper version (`v2`) is opened once more. `ledgerdemain status` shows whether the helper is there.

Signing for anyone sends the shortcut to Apple's servers to be signed; it needs to be signed in to iCloud.
