# Listy

Your school to-do list, run like a kitchen. Listy is a Mac app that takes the tasks you type in, reads your Mac's own calendars if you like, and hangs everything you have to do on a steel rail.

![Listy's Tasks page: order tickets hanging from steel rails, and a spike with the finished ones](docs/tasks.jpg)

> **Beta 1 (1.2.0-beta.1), for invited testers.** Listy is proprietary: see [LICENSE](LICENSE). You open it with the invite you were sent, and every update comes with a new one.

## Get started

You need a Mac with macOS 26 Tahoe or macOS 27 Golden Gate, Apple silicon or Intel. Those are the versions Listy is tested on.

> Listy is built to open on macOS 14 and 15 too, but it isn't tested there for now, so something may not work.

1. Open the **Listy.dmg** you were sent and drag Listy onto **Applications**.
2. Open Listy. The first time, macOS says it can't check the app. Press **Done** (not Move to Trash), then go to **System Settings → Privacy & Security**, scroll down and press **Open Anyway**.
3. Copy the whole invite message you were sent and press **Paste**.
4. Allow Calendar access, so what's in your Mac's Calendar shows too. It can wait.

## What's inside

| Page | What it's for |
|---|---|
| **Today** | What's next, your next seven days, your sticky notes, and work with no due date |
| **Tasks** | Every task as a ticket on the rail, as a sticky note, on one lined list, or both |
| **Calendar** | Everything together, by week or month |
| **Exam Prep** | For each quiz and exam: what it covers and its recordings, on one sheet |
| **Report** | What you finished today, and a look back or ahead once a week |

There's also a **focus timer**, a **receipt printer** for your day, and a **menu bar ticket** with what's due.

## You never have to open it

Press **⌃⌥Space** in any app, or click the slip of paper at the edge of the screen. Your notes and rail come in front of everything, with a line to type a new task on. Click a task under that line and its card comes up beside the pointer. Reminders have **Done**, **In an hour** and **Start timer** on them. Listy opens when you log in, and is only in the Dock while a window is open.

## On your desktop

![On the desktop: the receipt printer, sticky notes, the rail and the spike](docs/desktop.jpg)

Your tasks can sit on your Mac's desktop too, behind your windows. Choose what's there in **Settings → Look**, or from **Kitchen → On Your Desktop**.

| Do this | And |
|---|---|
| **Tick** a note or a ticket | It's done. A note burns; a ticket flies from the rail onto the spike |
| **Drag** a note | The paper and its tape lift off together, the paper bends and swings from your hand, and it sticks where you let go |
| **Drop** a receipt on the spike | Down the rod it goes, on top of your done tickets. At seven papers, a lighter comes in and burns the stack |
| **Pull an end** of the rail | It gets longer or shorter. Double-click an end for the whole width of the screen. The cord adds rails underneath, up to four |
| **Drag** the rail, the spike or the printer | They stay where you put them |
| **Click** a note or a ticket | Write on it. On your own, the first line is the title |
| **Right-click** a note | Hold it until later, start cooking it, or see its details. Your own notes get a due date and a color there too |
| **Right-click** a receipt | Spike it, burn it, copy it as text or throw it away |
| **Undo** | The slip of paper that appears for a few seconds |

**The receipt printer** keeps a receipt of your day: type what you did, pick how long it took or what it cost, and press **Return** to add the line. Tasks you finish print themselves. **PRINT** adds the totals and closes the day. Pull the paper to rip it off, then keep it, spike it or burn it.

**Two kinds of notes.** One note for each task, or every task on one lined list. Pick it in **Settings → Look**, or right-click a note.

![The Tasks page with one note for each task, and with every task on one lined list](docs/notes.jpg)

**Four rooms.** Corner café, Green kitchen, Pastry case and Evening café: each has its own wall, rail, paper, letters and colors.

![The Tasks page in all four rooms](docs/rooms.jpg)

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
| ⌘N | New task | ⌘1 to ⌘6 | The pages, in order |
| ⇧⌘N | New note on your desktop | ⌘K | Focus timer |
| ⌘R | Refresh | ⌘, | Settings |
| ⌃⌥Space | All your paper in front, from any app | | |

## Your data stays yours

- Tasks, notes and settings are kept on your Mac, or in your own iCloud Drive if you choose (**Settings → Privacy**).
- Listy has no sign-in to your school, to Google or to your email, and never asks for a password to them.
- Listy only reads your Mac's calendars. Changing events from Listy is off until you turn it on.
- Nothing about you is uploaded: Listy has no server, no analytics and no tracking. About every six hours it downloads one small signed notice from GitHub saying which versions may open.
- This repository holds the app's code and nothing else. A check fails the build if a data file is ever added.

**Settings → Privacy → Delete all my data from this Mac** removes your tasks, notes and receipts. Your Exam Prep folder stays, unless you turn on **Exam Prep folder too** first.

## More

- [The guide](docs/GUIDE.md): every page and setting, your calendars, widgets and Siri, known limits
- [For the admin](docs/ADMIN.md): inviting testers, updates and building Listy
- [Sound credits](Support/Sounds/CREDITS.md): every sound is a real recording, edited for Listy
- [Room credits](Support/Rooms/CREDITS.md): how the rooms were made, and whose letters are on their tickets
- [Security](SECURITY.md)
