# Listy

Your school to-do list, run like a kitchen. Listy is a Mac app that reads AnimoSpace (Canvas), your calendars and, if you like, Gmail and Google Classroom, and hangs everything you have to do on a steel rail.

![Listy's Tasks page: order tickets hanging from steel rails, and a spike with the finished ones](docs/tasks.jpg)

> **Beta 1 (1.2.0-beta.1), for invited testers.** Listy is proprietary: see [LICENSE](LICENSE). You open it with the invite you were sent, and every update comes with a new one.

## Get started

You need a Mac with macOS 14 Sonoma or later, Apple silicon or Intel.

1. Download **Listy.dmg** from [Releases](https://github.com/VeinThrall/listy/releases), open it and drag Listy onto **Applications**.
2. Open Listy. The first time, macOS may say it can't check the app: go to **System Settings → Privacy & Security** and press **Open Anyway**.
3. Copy the whole invite message you were sent and press **Paste**.
4. Sign in to AnimoSpace and allow Calendar access. Each is one button, and either can wait.

## What's inside

| Page | What it's for |
|---|---|
| **Today** | What's next, your sticky notes, your week as a ring, and work with no due date |
| **Tasks** | Every task as a ticket on the rail, as a sticky note, or both |
| **Calendar** | Everything together, by week or month |
| **Exam Prep** | For each quiz and exam: what it covers, its news, its files and its recordings, ready to download together |
| **Sticky Notes** | Notes for your desktop that keep themselves up to date: up next, exam countdown, this week, or your own words |
| **Report** | What you finished today, and a look back or ahead once a week |

There's also a **focus timer**, a **receipt printer** for your day, and a **menu bar ticket** with what's due.

## On your desktop

![On the desktop: the receipt printer, sticky notes, the rail and the spike](docs/desktop.jpg)

Your tasks can sit on your Mac's desktop too, behind your windows. Choose what's there in **Settings → Desktop**, or from **Kitchen → On Your Desktop**.

| Do this | And |
|---|---|
| **Tick** a note or a ticket | It's done. Notes go onto the spike; tickets on the desktop rail burn, or go on the spike if you prefer |
| **Drag** a note | Its tape peels off, the paper bends and swings from your hand, and it sticks where you let go |
| **Drop** a note or receipt on the spike | Done, and down the rod it goes. At seven, a lighter comes in and burns the stack |
| **Pull an end** of the rail | It gets longer or shorter. Double-click an end for the whole width of the screen |
| **Drag** the rail, the spike or the printer | They stay where you put them |
| **Click** a note or a ticket | Write on it. The first line is the title |
| **Right-click** anything | Burn it, hold it until later, give it a due date, change its color |
| **Undo** | The slip of paper that appears for a few seconds |

**The receipt printer** keeps a receipt of your day: type what you did, pick how long it took or what it cost, and press **PRINT**. Tasks you finish print themselves. Pull the paper to rip it off, then keep it, spike it or burn it.

## Adding a task

Press **+** (⌘N) and type it the way you'd say it. Listy picks out the kind, the day, the time and the course.

| You type | You get |
|---|---|
| `FDNACCT quiz fri 3pm` | A quiz for FDNACCT, Friday at 3:00 PM |
| `NSTP101 reflection every friday 5pm` | The same task every week |
| `read chapter 4, no due date` | A task for whenever |

## Keys

| | | | |
|---|---|---|---|
| ⌘N | New task | ⌘1 to ⌘7 | The pages, in order |
| ⇧⌘N | New note on your desktop | ⌘K | Focus timer |
| ⌘R | Refresh | ⌘, | Settings |

## Your data stays yours

- Tasks, notes and settings are kept on your Mac, or in your own iCloud Drive if you choose (**Settings → Privacy**).
- Sign-ins are in your Mac's Keychain. Your AnimoSpace password is typed into AnimoSpace's own page; Listy never sees it.
- Listy only reads your school and Google accounts. The one exception is two-way calendar sync, which is off until you turn it on.
- Nothing about you is uploaded: Listy has no server, no analytics and no tracking. About every six hours it downloads one small signed notice from this page saying which versions may open.
- This repository holds the app's code and nothing else. A check fails the build if a data file is ever added.

**Settings → Privacy → Delete all my data from this Mac** removes everything.

## More

- [The guide](docs/GUIDE.md): every page and setting, connecting Google, two-way sync, widgets and Siri, known limits
- [For the admin](docs/ADMIN.md): inviting testers, updates and building Listy
- [Sound credits](Support/Sounds/CREDITS.md): every sound is a real recording, edited for Listy
- [Security](SECURITY.md)
