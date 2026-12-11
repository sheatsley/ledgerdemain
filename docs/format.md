# Ledger format: "Waiting on Ryan"

ledgerdemain reads only this section of each repo's `ledger.md`.

## Rules

1. A ledger has exactly one `## Waiting on Ryan` heading. Only open items under it, up to the next `## ` heading, are synced.
2. An item is either a checkbox or a table row:
   - Checkbox: `- [ ] <optional ID> <title>`. Indented lines after it become the reminder's notes.
   - Table: columns `| # | Item | Notes |`. `#` is the ID, `Item` is the title, and `Notes` holds the notes.
3. An ID is optional and is a leading token such as `O-25` (`[A-Z]+-\d+`). It keeps the reminder linked to the item when the title is reworded. Without an ID, the item's identity is a hash of repo and title.
4. Checking the item off (`- [x]`) or removing it completes its reminder.
5. Optional `### <Kind>` sub-headings (for example `### Check` or `### Decide`) become a tag on the reminder.
6. Nothing outside this section is read, including Decisions, Done and anything else that mentions Ryan.
7. The sync tool warns about any `~/repos/*/ledger.md` that lacks the heading.

A ledger with nothing waiting keeps the heading with `None.` under it, so the sync doesn't warn. HTML comments and fenced code blocks are ignored.

## Example

```markdown
## Waiting on Ryan

### Check
- [ ] O-25 Spot-check the import counts against the source files
  Three sample files are in the shared folder.

### Decide
| # | Item | Notes |
|---|---|---|
| O-6 | `.gitignore` additions | Add `.DS_Store` and `__pycache__/` |
- [ ] Logo or plain word in the README header
```

## In Reminders

- Each item becomes a reminder titled `<repo>: <title>` in the `ledgerdemain` list.
- Notes become the reminder's notes. A `### <Kind>` sub-heading is appended to the notes as a hashtag (`#Check`), since other apps can't set Reminders tags.
