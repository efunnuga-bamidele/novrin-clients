# Novrin Clients

Your customers, what was talked about, and what is to be done next. On your Mac, for one person or a small business.

- **People and companies**, linked with each other: numbers, addresses, e-mail, tags, own fields, notes, a picture, and how they came to you.
- **One history** for each customer: calls, visits, messages, letters, jobs and notes, with day, time and what was agreed. ⌘E writes one down in a few seconds, by keyboard alone.
- **Follow-ups** on a day, also repeating. The page Today shows what is late, due and coming. What is late stays there until it is done.
- **Possible work** on a simple board with your own steps, with value and expected day. Totals for each currency, never mixed.
- **Files** kept with a customer. PDF, pictures and text open in the app.
- **In touch**: who has not been heard from for long, birthdays and other yearly days.
- **Search** over everything while you type, also the history.
- **Reading CSV and vCard**, seen before anything is added. Finding doubles, and merging two into one without losing anything.
- **Writing** CSV, vCard, a PDF for one customer, and one safe copy of everything.

An invented workshop shows how it works. ⌘Z takes it away again.

## What it does not do

- It writes no invoices and knows no payments.
- It sends no e-mail and makes no calls. A number or address opens in your own program, and only when you click it.
- It has no internet connection and needs no account. The address book of macOS is not read.
- No sound or notice, unless you switch it on in Settings. Then macOS asks you, and a notice says only how many follow-ups there are, never a name.

## When somebody asks about their data

- **Everything about one person** is one ZIP file: a paper to read, all data, a vCard and the files.
- **Remove Completely** takes one person out of your data, the list for undo, the files, and the earlier versions on this Mac. It cannot be undone, and says so before.
- Afterwards the app says what it cannot reach: safe copies and exports you saved, printed papers, backups such as Time Machine, and texts about others that name the person. It tells you how to clean a safe copy.

This helps with what privacy laws often ask for. It is no legal advice, and does not know which papers you have to keep.

## Your data is safe

- What you enter in a form counts when you press its button. Then it is saved by itself, half a second later, and can be undone until you quit.
- A damaged file, or one from a newer version, is never overwritten. The app says what is wrong.
- Older copies are kept by themselves, and a safe copy of everything is one file.
- The file is **not encrypted**: whoever can use your account on this Mac can read it, and a safe copy too. FileVault, in System Settings under Privacy & Security, protects the whole disk when the Mac is off or stolen.

All rules, and the file format, are in [docs/design.md](docs/design.md).

## Keys

| Key | Does |
|---|---|
| ⌘N, ⇧⌘N | new person, new company |
| ⌘E | write down a call, visit or message |
| ⌘T, ⌘D | new follow-up, new work |
| ⌘I | change the customer |
| ⌘F | search |
| ⌘L | link with another |
| ⌘O | read customers from a file |
| ⇧⌘A | add a file to the customer |
| ⌘P | pass on or print |
| ⌘S | save a safe copy |
| ⌘1 to ⌘5, ⌘, | the pages, Settings |
| ⌘Z and ⇧⌘Z | undo, redo |

## Limits

- Notices are planned for the next 50 days each time the app is open.
- The history cannot be read from CSV yet, only customers.
- It has been tried with invented customers only, **not yet with real lists or a real printer**.
- It has been tried on one Mac with Apple silicon, and the app is for Apple silicon only.

## Privacy

Your data stays in `~/Library/Application Support/Novrin Clients` on this Mac.

## Install

Needs macOS 14 or later and Apple silicon. The app is not signed with a paid Apple account, so macOS blocks it the first time. Try to open it once, then choose **Open Anyway** in System Settings, Privacy & Security.

## Build

- `macos/Sources/ClientsCore`: customers, history, follow-ups, merging, CSV, vCard, removing and the file, without the window.
- `macos/Sources/NovrinClients`: the app. It uses `novrin-kit`, which must be in the folder next to this one.
- `cd macos && swift test` runs the tests, `NOVRIN_SELFTEST=<empty folder> .build/debug/NovrinClients` drives the real window (`NOVRIN_PART` 1 and 2 are its halves), and `./package.sh` makes the app and the disk image.
- A debug build refuses to start without `NOVRIN_DEMO=1` or another folder of its own, so it never opens your real data.

MIT licence.
