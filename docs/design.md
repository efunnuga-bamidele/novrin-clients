# Novrin Clients: design

Customers, what was talked about, and what is to be done next, for one person or a small business. Calm and quick, not a large sales system. Mac first; the file is plain, so that other systems can follow.

No account, no internet. **The app sends nothing.** Invoices and payments are for Novrin Ledger, plans for Novrin Project, tasks without a customer for Novrin Tasks.

## Words

| Word | Meaning |
|---|---|
| customer | a person or a company |
| link | two customers that belong together: “Owner of”, “Partner of” |
| entry | one line of the history: call, visit, message, letter, job or note |
| follow-up | something to do for a customer on a day, once or repeating |
| work | possible or won work for a customer, on the board |
| step | a column of the board. Each is open, won or lost |

## Days and time zones

- **A day is a day on the calendar, without a time zone.** A follow-up for 1 March is due on 1 March wherever the Mac is.
- An entry has the day and, if wanted, the time on the wall clock where it was written. It is never converted. An hour that comes twice when the clocks change is simply written twice.
- “Today” is worked out from the clock and the zone of the Mac, anew at midnight, after sleep, and when either is changed.
- An entry cannot be for a day that has not come yet; that is a follow-up.

## Follow-ups

- **A follow-up stays until it is marked as done.** One that is late is never moved or dropped by itself; it stays at the top of Today, with how late it is.
- **Repeating, on fixed days**: every 1 to 999 days, weeks, months or years from a first day. Each date is worked out from the *first* day, not from the last one: 31 January, 28 February, 31 March; 29 February comes back in leap years, and is 28 February in others.
- **Repeating, after it is done**: the next one is counted from the day it was done.
- *Done* writes a finished follow-up into the history, and moves a repeating one to its next date, always after today and after the date that was done. When dates were passed over, the app says how many.
- *Later* moves only this one date; the series stays as it is.
- When the next date would be after the year 2200, the series ends, and the app says so.
- **macOS notices** are off until the user switches them on, and only then does macOS ask. One notice at 9:00 for each day with follow-ups, with only their number, **never a name**, because it can appear on a locked screen. macOS keeps a limited number, so the next 50 days are planned, each time the app is open.

## Not heard from

The last call, visit, message, letter or job counts; a note does not. For a company also those with its people. Without any, the day on which the customer was added. After 90 days (can be changed, also for one customer, also to never) the customer is on the list, with the follow-up that is planned, if there is one.

Yearly days, such as birthdays, are shown 30 days ahead. 29 February is shown on 28 February in other years. The year may be missing.

## Work and money

- An amount is a whole number of ten-thousandths, in the file as text. Never a binary fraction.
- **Totals are for each currency, never added across currencies and never converted.** Work without a value is counted and named.
- Steps can be renamed, added, moved and removed when empty. One open, one won and one lost step always stay.

## Merging two into one

Doubles are only proposed, never merged by themselves. Two are proposed when they are of the same kind and have the same name, e-mail or telephone number. The reasons are shown. A number that more than 20 share is a switchboard and no reason; the app says so. “Not the same” is remembered.

A merge shows beforehand what comes out, and is one step for undo. **Nothing is lost:**

- Telephone numbers, e-mail, addresses, tags, days, own fields, files and links of both. Only what is the same is not kept twice: a number with the same digits, an e-mail with the same letters, each with the same label.
- Another name goes into the field “Also called”, another source into “Also came by”. Missing parts of the name are filled only when the rest does not contradict and first or family name is the same; a shared title is no reason.
- Notes are put one below the other; only a note that stands in the other as whole lines is not kept twice. A second picture goes to the files.
- History, follow-ups and work of both.
- Two different birthdays both stay, and the app points at them.
- A person and a company cannot be merged; they are linked. When something would be beyond a limit, nothing is merged.

## Reading files

Nothing is added before it was seen. Everything that was added is one step for undo.

**CSV**: at most 20 MB, 100,000 lines, 100 columns. UTF-8, UTF-16, and old Windows, Mac and DOS letters; the app shows how it read them, and it can be changed. The user chooses what each column is; the app proposes it from the first line. A birthday such as 03/04/1980 can be read in two ways: when no line settles it, the app asks.

**vCard** 2.1, 3.0 and 4.0, at most 100 MB: folded lines, quoted-printable, old letters, grouped labels as Apple writes them, days without a year. A picture is made smaller and written anew. A picture that is only an address is not fetched. What the app has no place for is counted and named.

- Lines that are not read are shown with their number and the reason. A text that is too long is shortened, and the line is named. Of numbers, addresses and tags at most 100 are taken from one line, and reading ends there, so that one overfull cell costs no time. Reading can be stopped.
- A form of address alone (“Firma”, “Mr”) is no name. Nobody without a name is taken for the same.
- When somebody is added to and has another birthday or name in the file, both are kept and the app names them afterwards.
- A customer who has 100 tags already does not get the tag for all; that is said and does not stop the others.
- **Already there** is only somebody with the same kind, the same name *and* the same e-mail or number. The user chooses: add to them (as in merging, nothing is lost), leave out, or add as new. When two such customers are there, the line is added as new.
- The company of a person is linked by its name when exactly one company has it. When there is none, it is added. When there are several, the name becomes a field, and the app says so.

## Writing files

- **CSV**: seven tables in a new folder, UTF-8 with a mark for Excel. Texts that begin like a formula (`=`, `+`, `-`, `@`, a tab or a line end) get a `'` in front; reading takes exactly that away again. The table of customers can be read again.
- **vCard** 3.0. Notes, tags, own fields and the source are only in it when wanted, because a card is often passed on.
- **Sheet** (PDF) for one customer, with or without history.
- **Everything about one person**: one ZIP file with a readable sheet, `data.json`, a vCard and the files. Where others are named in it, or this person in the records of others, the app says so.
- **Safe copy**: one ZIP file, not compressed, with everything.

## Removing

- **Remove** takes away a customer with history, follow-ups, work and links. It can be undone until the app is closed. Older copies still have the customer.
- **Remove completely** is for good, and says so before. In this order: out of the data, the list for undo is emptied (all of it, because older steps hold the person too), the file is written without making an older copy of the state before, the files that no other customer has are deleted, and, unless switched off, the person is taken out of the older copies on this Mac.
- Before that, the removal is written down in a small hidden file, `.erasing`, with hidden keys and checksums and no name. When the app is killed in between, also before the file was saved, it finishes at the next start, because the user had confirmed it, and shows the same result. When somebody was out of the file already, the app has no name to look for any more, and says that. An older copy that could not be written is tried again at each start.
- Customers have a hidden key that never changes and that a merge carries along. The older copies are searched by it, so that nobody else is taken out by mistake.
- Afterwards the app says what it did, and **what it cannot do**: safe copies, exports and printed sheets that were saved elsewhere, backups such as Time Machine, and files it could not read. Older copies where another card or a text still has the name, e-mail or number are counted, because the app does not change those; all older copies can be deleted in Settings. The names and days of the last safe copies are listed. To clean a safe copy: bring it back, remove the person, save a new one.
- Texts about *others* may still name the person. The app looks for the full name as whole words, the e-mail addresses, and the numbers however they are written; it says that this is all it looks for, lists the places and changes nothing there.
- Open windows with files of the person are closed.
- Files that nothing uses any more, not even an older copy, are deleted when the app starts, but only after 30 days: the data that knew them may come back, by hand or out of a backup. The files of somebody removed completely go at once.
- When the person had been merged into somebody else in an older copy, and that was taken back later, the other one is taken out of that copy too, and the app says so. Out of the present data only the person goes.
- Deleted files are not overwritten on the disk. FileVault protects against somebody reading them there.

## Files with a customer

Copied into the folder of the app under their checksum, so that the same file is kept once and a change is noticed. At most 200 MB each. PDF, pictures and plain text open in the app; the rest in its own program, as a copy marked as coming from elsewhere, so that macOS looks at it first. A long name is shortened in front of its ending, and the shortened name is the one that is judged. Programs and scripts are not opened, only saved. These copies are deleted when the app closes and when it starts.

## Telephone, e-mail and web

Only text until clicked. Then the user's own program opens, with the number or address alone. Only `http` and `https` for the web.

## The file

`~/Library/Application Support/Novrin Clients/clients.json`, UTF-8 JSON, and `Files/` beside it, readable for the user only. **Not encrypted**, and the app says so.

```json
{ "format": "novrin-clients", "version": 1, "next": 57, "settings": { }, "steps": [ ], "apart": [ ],
  "contacts": [ { "id": 7, "key": "…", "kind": "person", "first": "Ada", "last": "Example", "phones": [ { "label": "Mobile", "text": "+49 30 5550 101" } ] } ],
  "links": [ { "id": 9, "from": 7, "to": 8, "role": "Owner" } ],
  "entries": [ { "id": 12, "contact": 7, "kind": "call", "at": "2026-12-30 10:15", "text": "…", "agreed": "…" } ],
  "followUps": [ { "id": 13, "contact": 7, "text": "…", "day": "2027-01-31", "repeats": { "every": 1, "unit": "month", "anchor": "2026-12-31", "turn": "2027-01-31", "fromDone": false } } ],
  "deals": [ { "id": 14, "contact": 7, "title": "…", "step": 1, "value": "1250.5", "currency": "EUR" } ] }
```

- A file is taken as a whole or not at all, and checked when read and before every saving.
- Saved half a second after a change, at the latest every three seconds, on a thread of its own. Written beside the file, brought to the disk, then renamed.
- **Damaged:** it stays; only when the user goes on with an older copy or empty is it renamed, never deleted. **Newer:** it stays and nothing is changed. **Gone:** the app says so. **Changed by another program:** that version is kept beside it.
- **Too large:** what would be larger than 600 MB is not written, because it could not be opened again; from 540 MB the app says so.
- Older copies: before the first change of a run, then at most one an hour. The newest 6 stay, and the last of each of the latest 8 days.
- Undo for every change until the app is closed, 200 steps. One running app for each folder.

Limits, so that a file from a stranger cannot stop the app: 100,000 customers, 1,000,000 entries, 200,000 follow-ups, 50,000 pieces of work, 200,000 links; 100 numbers, addresses, days, fields and tags, and 200 files for each customer; 200 letters for a line, 10,000 for a text; 600 MB for the file. An amount up to 9,999,999,999. Work is at most in proportion to their number; pictures in a vCard file are read up to two thousand million points together.

## The window

Pages: Today, Customers, Work, In Touch, Import and Doubles, Settings.

- **Today**: late, today, the next 14 days, yearly days, and work whose day has passed.
- **Customers**: the list with search; beside it the chosen one with one history. Search looks at everything, also the history, with each key; every word must fit; a telephone number is found however it is written, also with and without the code of the country.
- **Quick entry** (⌘E): who, what, and if wanted what was agreed and when to follow up (`3d`, `2w`, `fri`, `12 Jan`). By keyboard alone; Return saves.
- When a customer is asked for, whoever has the typed name comes before a company that only has such a person, and Return takes the first. Two of the same name are shown with their e-mail or number.
- A form has one button; pressed, it is one step for undo. What cannot be read is marked, and never counts as an older value.
- The example is an invented business, offered only while there is nothing of one's own.
- Quitting saves first. When that fails, the app asks. A form with something typed or chosen asks too, and so does work under way, such as a safe copy; half a copy or half a folder of tables does not stay behind. Notices that are not planned yet are planned first, for at most three seconds.

## Later

History from CSV, times for follow-ups, letters from templates, several users, encryption of the file, other systems.

## Code

`ClientsCore` has no window: `Model`, `Rows` (fast tables with undo), `Check`, `Editor`, `Book` (what belongs to whom, search), `Repeats`, `Merge`, `Doubles`, `CSV`, `CardFile` (vCard), `Incoming`, `Export`, `Archive` (ZIP), `Keeper`, `Traces` (removing). `NovrinClients` is the app.
