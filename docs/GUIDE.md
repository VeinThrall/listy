# The Listy guide

Everything in more detail. For a quick start, see the [readme](../README.md).

- [The pages](#the-pages)
- [Tasks: the kitchen](#tasks-the-kitchen)
- [On your desktop](#on-your-desktop)
- [The menu bar](#the-menu-bar)
- [The focus timer](#the-focus-timer)
- [Connecting your accounts](#connecting-your-accounts)
- [Settings](#settings)
- [Widgets and Siri](#widgets-and-siri)
- [Where your data is](#where-your-data-is)
- [Known limits](#known-limits)

## The pages

**Today.** A quick-add line, your sticky notes, the next thing due, what's due today and tomorrow, your week as a ring (or two weeks, or the term), the exams coming up, and work with no due date.

**Calendar.** Everything by week or month. What you've finished is crossed out. The funnel at the top right hides a source.

**Exam Prep.** Every quiz and exam in the next 45 days gets a pack, gathered each time Listy reads AnimoSpace:

- what to expect: time limit, questions, attempts, points, and the sentences that say what's covered
- the announcements about it (and matching emails, if Gmail is connected)
- its files, reviewers first, and the class recordings
- one button to download them all into a folder, with a one-page prep sheet

With **Settings → Reminders → Download my review files that day** on, a pack downloads by itself on the day you should start reviewing (at least three days before).

**Sticky Notes.** Notes that keep themselves up to date on your desktop: Up next, Today & tomorrow, Exams countdown, No due date, This week, the focus timer, or your own text. Each has its own paper, pattern, lettering, size, tape and tilt. The eye under a note puts it on your desktop or takes it off.

**Report.** Your day (what's done, what's still due, what's tomorrow) and your week. Pick Friday or Sunday evening for a look back, or Monday morning for a look ahead.

## Tasks: the kitchen

The three buttons at the top right show your tasks as **tickets on the rail**, as **sticky notes**, or as **both**.

- **A ticket** shows its station, how long is left, the course and time, any steps, and your note. The countdown is grey when there's time, orange within three days, and red within a day or once it's late.
- **The box** marks it done: the ticket flies to the spike, and a slip with **Undo** stays for a few seconds.
- **Click a ticket** to write on it: the title and note of your own task, or your note on a task from school.
- **The pan** starts cooking it, which marks it as in progress. The pan then turns into a timer that opens the focus timer for it.
- **⋯** has the rest: details, hold it until later, pin your own task to Today's sticky board, or "Not for me" for things you don't need to do.
- **Steps** break a task into parts. Add them in Details and tick them on the ticket.
- **The spike** holds seven done tickets. At seven, a lighter comes in and burns them. The flame beside it burns them sooner. Your tasks stay done; only the paper burns.
- **The green tick at the bottom left** opens everything you've finished. Held and missed tasks show beside it when there are any.
- **Work with no due date** hangs on its own rail at the end. AnimoSpace's own calendar never shows it.
- **Work you've turned in** on AnimoSpace or Classroom is marked done for you.

**Stations** are the colored groups above the rail: Exam, Quiz, Assignment, Discussion, Deadline and Other. Change their names, colors, order and the words that send a task there in **Settings → Stations**. A ticket goes to the first station its words match.

**Courses.** The funnel at the top right lists your courses. Untick one to hide its tasks everywhere.

**Adding a task** (⌘N). Type it the way you'd say it. Listy understands today, tonight, tomorrow, weekdays, dates like "dec 18" or "12/18", "in 3 days", times like "3pm" or "15:00", "every friday" or "monthly", "no due date", your course codes and your station names. A weekday means the next one, counting today. With no time, it's due at 11:59 PM. **More** has the course, repeats and a note.

## On your desktop

Choose what's there in **Settings → Desktop**, in the Kitchen menu, or by right-clicking anything on the desktop: nothing, sticky notes, the rail, or both; the receipt printer; and the notes from the Sticky Notes page. It all sits behind your windows, on every Space, and stays where you put it.

**Sticky notes.** Drag one to move it. Drop it on the spike to finish it. Click it to write; the first line is the title, and clicking away saves. Right-click for Burn it, Hold until, Due, Color, Details and more.

**The rail.** Drag the rail to move it, or either end to make it longer or shorter; it clicks as each ticket fits and settles on whole ones. Double-click an end for the full width of the screen, and again to go back. The round knobs slide the tickets along when there are more than fit.

**The receipt printer.** Type what you did, pick 15m, 30m, 1h, 2h or your own, or an amount, and press PRINT. Tasks you finish print themselves, with the time you focused on them. The arrow on the printer adds the totals. Pull the paper to rip it off; it starts a new receipt. Right-click a receipt to spike it, burn it, copy it as text or throw it away.

## The menu bar

The ticket in the menu bar shows how many tasks are due today or late, or the time left while the focus timer runs. Click it for your next tickets: the box marks one done, and clicking a ticket opens its details. The buttons start the timer, refresh, add a note, open Listy and change what's on your desktop.

Every action is in the menus at the top of the screen too, with its keys.

## The focus timer

⌘K, or the timer on a ticket that's cooking. Pick 25, 50 or 90 minutes, or use − and + for five minutes at a time. While it runs you can add five minutes, pause or stop. It keeps going if you leave the page or close the window. When it's done, a bell rings, and the time is added to the task, your receipt and your reports.

## Connecting your accounts

Everything is in **Connections**, at the bottom of the sidebar.

### AnimoSpace

Press **Sign in** and use AnimoSpace's own page, two-step sign-in included. Listy only reads it: it never submits, posts or changes anything. When your sign-in runs out, Listy renews it if AnimoSpace allows, or asks you to sign in again.

Another school on Canvas? Under **Options** you can use its calendar feed link or an access token instead. A feed link only has dated work, so Exam Prep and work with no due date need a sign-in or a token.

### Calendars

Press **Allow**. Listy reads your Mac's own Calendar, so iCloud, Google and Outlook all work once they're in **System Settings → Internet Accounts**. The + opens that page.

### Gmail and Google Classroom

Optional. Google asks every app for its own key, so you make one for yourself. It's free and takes about ten minutes.

1. At <https://console.cloud.google.com/>, create a project, for example "Listy".
2. Under **APIs & Services → Library**, turn on the **Google Classroom API** and the **Gmail API** (and the **Google Calendar API** if you want two-way sync).
3. Under **Google Auth Platform**, fill in **Branding**, and under **Audience** choose **External** and add your own address as a test user.
4. Under **Clients → Create client**, choose **Desktop app**, and copy its Client ID and Client secret.
5. In Listy, turn on Gmail or Classroom in **Connections**, paste both, and press **Connect Google account**.

Listy asks only for what you turned on:

| You turned on | Google permission |
|---|---|
| Classroom | `classroom.courses.readonly`, `classroom.coursework.me.readonly` |
| Gmail deadlines | `gmail.readonly` |
| Google Calendar | `calendar.readonly` |
| Google Calendar with two-way sync | `calendar.events`, `calendar.calendarlist.readonly` |

Good to know:

- While your Google project is in Testing, Google ends the sign-in after seven days. Setting it to **In production** avoids that; for an app only you use, Google shows a warning you can click past.
- If your school's Google blocks it ("access blocked"), add the account to your Mac's Calendar instead: class calendars carry most Classroom due dates.
- Listy reads Canvas notification emails for their exact due date, and scans other emails that mention a deadline, exam or quiz for a date. Email text is only searched for dates; nothing in it is ever acted on.

### Two-way sync

Off until you turn it on, separately for Apple and Google. With it on, you can create, edit and delete events from Listy (deleting always asks first), and copy school deadlines into a calendar of your choice so they're on your phone too. Listy marks its copies and only ever changes those.

### When it syncs

Every 15 minutes (**Settings → Advanced**), when your Mac wakes, when the internet comes back, and when you press ⌘R. If a source can't be reached, its tasks from the last good read stay on your list and Connections says so.

## Settings

| Tab | What's there |
|---|---|
| **General** | School colors (De La Salle or UP), Light, Dark or Black, a background, sounds and their volume, and what happens when the window is closed: keep running in the menu bar, hide the Dock icon, open at login |
| **Desktop** | What sits on your desktop, and whether a done ticket burns or goes on the spike |
| **Reminders** | Reminders before deadlines, when to start reviewing for exams, and the daily and weekly reports |
| **Stations** | The groups your tickets are sorted into |
| **Privacy** | Who's signed in, where your data is kept, what leaves your Mac, and deleting it all |
| **Advanced** | Time zone, how far to look ahead, your term's dates, how often to sync, and the setup again |

## Widgets and Siri

Listy has a small, a medium and a large widget, and answers Siri and Shortcuts:

- "Add a task in Listy"
- "What's next in Listy"
- "Mark my next task done in Listy"
- "Start a focus timer in Listy"

macOS only loads these from an app signed in Xcode, so the .dmg doesn't have them. To build one that does: install Xcode, `brew install xcodegen`, run `xcodegen generate` in this folder, open `Listy.xcodeproj`, choose your team for both targets, and press Run.

## Where your data is

| What | Where |
|---|---|
| Tasks, notes, receipts, reports | `~/Library/Application Support/Listy`, in a folder only you can open, or `iCloud Drive/Listy` |
| Exam Prep downloads | `Documents/Listy Prep`, or `iCloud Drive/Listy/Prep packs` |
| Sign-ins, tokens and feed links | One item in your Mac's Keychain. After an update, macOS may ask once for your Mac's password: press **Always Allow** |

Listy talks to AnimoSpace (or your school's Canvas), Google if you connect it, and GitHub for the update notice. Nothing else.

Listy used to be called Animo Deadlines. Its tasks, notes, settings and sign-ins move over by themselves the first time you open Listy.

## Known limits

- Calendar feeds don't expand repeating events. Canvas due dates don't repeat, so this mostly affects class schedules.
- Exam Prep finds files and recordings posted on or linked from AnimoSpace. Zoom and Stream recordings open in your browser.
- Finding dates in emails that aren't from Canvas is a best effort. Each task links to its email.
- Canvas emails don't say which year, so Listy takes the nearest one.
