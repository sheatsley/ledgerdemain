# Sections

Ledgerdemain puts each reminder in a section of the list named after its repo, and titles it with the issue's title alone. Outside a section, a reminder is titled `<repo>: <issue title>`.

## How

EventKit, which Ledgerdemain uses for everything else, can't see or set sections, and neither can AppleScript or, on macOS 27, Shortcuts. So Ledgerdemain calls Apple's private ReminderKit framework for them (`Sources/ReminderKitBridge`), the way the Reminders app does. It goes through the Reminders daemon like any other change, so it syncs through iCloud. Nothing reads or writes the Reminders database, and Ledgerdemain needs no access beyond Reminders.

ReminderKit is private: any macOS release can change it. Ledgerdemain loads it at run time and checks every class and method it uses first. Where one is missing, sections are off (`ledgerdemain status` says so) and reminders stay in the list as before. macOS 15, for one, lacks the call that reads a reminder's section.

## What a sync does

1. EventKit creates each new reminder as before: titled `<repo>: <issue title>`, with its `ledgerdemain://item/…` URL.
2. Every open reminder of a waiting issue belongs in its repo's section, which is created if the list doesn't have it.
   - A reminder made in this sync is put there right away.
   - Any other is checked first. One already in its section is left alone; one in another section, or in none, is moved there.
   - A reminder still titled `<repo>: …` loses the prefix once it is in its section.
3. The list's sections are put in alphabetical order (ignoring case, numbers by value, as the Finder sorts), which also puts a section made in this sync in its place. The order is saved only when it is out of order, so a sorted list is left alone.
4. If a step fails, that reminder and the rest stay as they are (a reminder not placed yet keeps its prefix), and the next sync tries again. The failure is in the log (or printed by `ledgerdemain sync`).

The list mirrors the issues: if you move a reminder to another section, or out of one, the next sync moves it back (the log says `moved <key> back to its section`), and if you reorder the sections, the next sync sorts them again (`sorted sections: …`). Failing to sort leaves the order as it is, with a warning, and doesn't affect the rest. The first sync with sections moves the reminders made before into their sections the same way.

Deleting a section in Reminders deletes the reminders in it; Ledgerdemain never deletes sections.

## After a macOS update

`ledgerdemain status` says whether sections are available. If they stop working, `scripts/rkspike.m` tries the same calls on their own, on a scratch list (`ledgerdemain-spike`); how to build and run it is at its top. It prints which step fails. `scripts/rksort.m` does the same for ordering sections.
