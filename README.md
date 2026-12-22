# Listy for Mac

> **Beta 1 (1.2.0-beta.1), for invited testers only.** Listy is proprietary: see [LICENSE](LICENSE). Testers open it with the invite they were sent, and each update comes with a new one. The admin signs in separately, with Touch ID (see [Beta testers and the admin](#beta-testers-and-the-admin)).

Everything you have to do for school, in one calm place. Listy is a native macOS app that brings together AnimoSpace (Canvas), your calendars, and (if you like) Gmail and Google Classroom. It keeps everything on your Mac.

> **Listy used to be called Animo Deadlines.** Updating keeps your tasks, sticky notes, settings and sign-ins. The installer replaces the old app (and its Dock and Desktop shortcuts). If you install from the .dmg instead, Listy offers once to move the old Animo Deadlines app to the Trash. Because macOS treats Listy as a new app, it asks once more for Calendar and notification access, and may ask once to let Listy use the sign-ins Animo Deadlines saved.

The window has a sidebar with six places:

- **Today**: what's next, what's due today, your week at a glance, upcoming quizzes and exams, a **No due date** list for activities that never show up in a calendar, and **task notes** (sticky notes or order tickets, your pick) that can sit on your Mac's desktop too
- **Tasks**: your kitchen. Tasks hang as tickets on a rail. Start **cooking** the ones you're working on, press **Done** and the ticket is pushed onto a metal spike; at seven, a lighter slides in and burns them
  - Steps inside a ticket, **Hold** and **Void**, **Quick add** ("FDNACCT quiz fri 3pm", "Read chapter 4, no due date") and repeating tasks
  - A **No due date** lane at the end of the rail
- **Calendar**: week and month views of everything combined
- **Exam Prep**: for each quiz and exam, the app gathers the announcements about it, what it covers, the quiz settings (time limit, questions, attempts), the course files and the class recordings. **Download all** saves the files with a one-page prep sheet
- **Sticky Notes**: little notes that live on your desktop, behind your windows: Up next, Today, Exams countdown, No due date, This week, the focus timer, or your own text. Make each one yours: paper color, a soft gradient or frosted glass, font, text color, alignment, spacing, bullets, size, corners, tilt, lines or grid, tape, border and a sticker
- **Report**: a short daily report and a weekly shift report on the day you choose

Plus a **focus timer**, exam heads-ups, a menu bar panel, desktop widgets, Siri and Shortcuts, gentle sounds made for the app, **DLSU or UP school colors**, and Light, Dark or Black appearance with your own background.

**Your data stays yours.** Tasks, ticks, steps, notes and sticky notes are saved on this Mac, or in your own iCloud Drive if you choose. Sign-ins live in the macOS Keychain. Nothing is ever uploaded to GitHub, to the app's makers, or to any server of ours. There isn't one. See [Privacy](#privacy-and-safety).

---

## 1. Install

Pick whichever fits. All three give you the same app (widgets and Siri are covered in section 9).

### Easiest: download the .dmg

If someone has set up the GitHub build (below) and shared a link:

1. Download **Listy.dmg** and open it.
2. Drag **Listy** onto the **Applications** folder next to it.
3. Open it from Applications. A short setup starts.

If macOS says it can't check the app for malicious software, right-click it, choose **Open**, then **Open** again. You only do this once. On macOS 15 Sequoia, try to open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. A notarized build (see below) skips this step.

### One file: Install Listy.command

The single installer file has the whole app packed inside. Send it to anyone with a Mac (macOS 14 Sonoma or later):

1. Open **Terminal** (press ⌘ Space, type `Terminal`, press Return).
2. Type `bash ` (with a space after it), drag **Install Listy.command** into the Terminal window, and press Return.
3. If Apple asks to install the **Command Line Tools**, click **Install**, wait for it to finish (about 10 minutes), then repeat step 2.
4. Wait 3 to 5 minutes while it builds.
5. It asks where you want shortcuts: **Dock and Desktop**, **Desktop only** or none. The app is also in Launchpad and Spotlight (⌘ Space, type *Animo*).
6. The app opens and a short setup starts. A disk image, **Listy.dmg**, is also saved on your Desktop for copying the app to another Mac.

If the build stops, the installer tries once more from a clean start, then copies the real error lines to your clipboard and saves the full log on your Desktop as **Listy build log.txt**. Paste the copied errors into your chat with Claude.

Run the same file again to update the app (your settings and tasks stay) or to remove it. To make a fresh installer after changing the code, run `./scripts/make-installer.sh`; the GitHub build makes one too.

### From the project folder: double-click the installer

1. Unzip **Listy-mac.zip**.
2. In the folder, double-click **Install Listy.command**. (If macOS blocks it, right-click it, choose **Open**, then **Open**.)
3. A Terminal window shows the progress. The installer:
   - checks that you have macOS 14 Sonoma or later,
   - installs Apple's free Command Line Tools if they're missing (Apple shows a window; click **Install**, wait about 10 minutes, then double-click the installer again),
   - checks Swift (5.9 or later), the Xcode license and free disk space (about 1.5 GB),
   - builds the app (3 to 5 minutes the first time),
   - puts it in **Applications**, adds it to Launchpad and Spotlight, and offers a Dock icon and a Desktop shortcut,
   - saves **Listy.dmg** on your Desktop and opens the app.

No Xcode needed. To update later, double-click the installer again; your settings and tasks stay. **Uninstall Listy.command** removes the app, its Dock icon and Desktop shortcut, and everything it saved on your Mac.

A disk image made on your own Mac isn't signed by Apple, so on another Mac it gets the right-click → **Open** prompt described above. The GitHub build can be signed and notarized.

### Make a download link with GitHub (no Mac needed)

GitHub can build the app on its own Macs, for free:

1. Create a repository on github.com and upload this folder to it (the **.github** folder included).
2. Go to the **Actions** tab, choose **Build Mac app**, then **Run workflow**.
3. In about 10 minutes, open the finished run and download **Listy** under Artifacts. Inside is the .dmg, for Apple silicon and Intel Macs.
4. To get a link you can share, create a release instead: add a tag like `v1.0` (on GitHub: **Releases → Draft a new release → Choose a tag → v1.0 → Publish**). The .dmg is attached to the release when the build finishes.

The tests run first, so a broken build never gets published.

**No security prompt at all:** with a paid Apple Developer account ($99 a year), add the six secrets listed at the top of `.github/workflows/release.yml`. The app is then signed with your Developer ID and notarized by Apple, so it opens with a plain double-click.

### Build it by hand

```bash
cd Listy
./scripts/build-app.sh      # makes build/Listy.app
./scripts/make-dmg.sh       # optional: makes build/Listy.dmg
swift test                  # optional: about 200 checks of parsing, grouping, dates, colors and settings
```

You need macOS 14 or later and Xcode or the Command Line Tools (`xcode-select --install`). Build with the script rather than running from Xcode: the script adds the Info.plist that macOS requires before an app can ask for Calendar access.

If a build stops with an error, copy the first line that says `error:` (file name and line number included) and send it to me to fix.

---

## 2. First launch

A short setup opens the first time:

1. **Connect**: sign in to AnimoSpace and allow Calendar access (both explained below). Each has one button.
2. **Plan**: how far ahead you want to plan: this week, two weeks, or the whole term.
3. **Reports**: when your weekly shift report arrives (Friday, Sunday or Monday), and whether you want a short daily report.

Anything you skip can be done later in **Connections** (bottom of the sidebar) or **Settings**. To see the setup again: **Settings → Advanced → Take the setup quiz again**.

---

## 3. Connect AnimoSpace

Open **Connections** and click **Sign in to AnimoSpace**. A small window shows the normal AnimoSpace sign-in page. Sign in the way you always do (including your school's two-step sign-in). That's it: no links or tokens to copy.

What you get once you're signed in:

- Every assignment, quiz and exam, labelled with the course code (for example FDNACCT), each linking to the original page.
- **Activities with no due date.** These never appear in the AnimoSpace calendar, so other apps miss them. The app finds open, unsubmitted work with no due date and lists it under **No due date**.
- Work you've already turned in is ticked off for you.
- **Exam Prep material**: announcements, quiz settings, course files and class recordings (Zoom, Microsoft Stream, YouTube, AnimoSpace media and others).

**Safe by design**
- The app only *reads* AnimoSpace. It never submits, posts or changes anything.
- Your sign-in is kept in the macOS Keychain. Your password is typed into AnimoSpace's own page and never seen or stored by the app.
- When your sign-in expires, the app quietly renews it if AnimoSpace allows, or asks you to sign in again.
- **Sign out** removes it from the Keychain and clears the sign-in window's cookies.

### Other ways to connect (other schools)
Under **Connections → AnimoSpace → Other ways to connect**:
- **Calendar feed link**: in Canvas, open **Calendar → Calendar Feed** and paste the link. Dated work only, and no Exam Prep material.
- **Access token**: for schools that let students make one (**Account → Settings → + New Access Token**). Enter your school's Canvas address and the token.

Both are stored in your Mac's Keychain. Treat them like passwords.

---

## 4. Optional: connect Gmail and Google Classroom directly

You only need this to find deadlines in Gmail or to read Classroom coursework directly. Your Google *calendars* don't need it: see section 5.

Google requires each app to have its own OAuth client. Because this is your personal app, you make one in your own Google Cloud project. This is free and takes about 10 minutes.

1. Go to <https://console.cloud.google.com/> and create a project, for example "Listy".
2. Under **APIs & Services → Library**, enable the APIs you'll use: **Google Classroom API**, **Gmail API** and **Google Calendar API**.
3. Under **Google Auth Platform** (also called the OAuth consent screen):
   - **Branding**: enter an app name and your email.
   - **Audience**: choose **External** and add your own Gmail or DLSU address as a **test user**.
4. Under **Clients → Create client**, choose application type **Desktop app**.
5. Copy the **Client ID** and **Client secret** into **Settings → Google** in the app.
6. Choose what to use: **Google Classroom**, **Gmail deadlines** and/or **Google Calendar**. Optionally turn on **Two-way sync** for the calendar.
7. Click **Connect Google account**. Your browser opens, you approve, and it returns to the app.

The app only asks for what you turned on:

| You turned on | Google permission requested |
|---|---|
| Google Classroom | `classroom.courses.readonly` and `classroom.coursework.me.readonly`: your classes, their classwork, and your own submissions; read only |
| Gmail deadlines | `gmail.readonly`: read only; it never sends, labels or deletes |
| Google Calendar (read) | `calendar.readonly` |
| Google Calendar + two-way sync | `calendar.events` and `calendar.calendarlist.readonly` |

If you change these choices later, the app asks you to **Reconnect**.

**Good to know**
- While your Google project is in **Testing**, Google lets sign-ins last only 7 days, so you'll need to reconnect weekly. To avoid that, set the project's publishing status to **In production**. For an app only you use, Google shows an "unverified app" warning that you can click past.
- **If DLSU's Google Workspace blocks the app** (you'll see "access blocked" or "admin policy"): for the calendar, turn on **Read Google Calendar from its secret iCal address instead** and paste the address from Google Calendar → Settings → your calendar → Integrate calendar. Classroom due dates also appear in each class's calendar in Google Calendar, so ticking those calendars works as a Classroom fallback. Gmail has no equivalent fallback; it needs the OAuth client to be allowed.

### What Google Classroom shows
- Classwork with a due date from your **active** classes, labelled with the class (or its course code, such as FDNACCT, when the class name has one).
- Work you've **turned in** is crossed out.
- Each item links to the assignment in Classroom.
- Classwork with a due date but no time shows as due that day.
- If Classroom also emailed you about an assignment, or it appears in a class calendar, the copies are grouped into one item.

### How Gmail deadlines are found
- **Canvas notification emails** ("Assignment Created", "Due Date Changed") are read for the exact due date, course code and AnimoSpace link.
- **Other emails** matching your search (default: deadline, due, exam, quiz, submission, or starred, from the last 45 days) are scanned for an explicit date. Dates in the subject count most.
- **Starred emails with no date** appear in their own section so they don't get lost.
- Graded, answer key and similar notices are skipped.
- Email text is only searched for dates. It's never acted on.

---

## 5. Connect your calendars (iCloud, Google, Outlook)

The easy way, with no setup keys: the app reads your Mac's **Calendar** app, so any account you add to your Mac shows up.

1. In **Connections → Calendars**, click **Allow Calendar access** and approve the macOS prompt.
2. To add Google or Outlook, click **Add Google or Outlook…**. It opens **System Settings → Internet Accounts**. Add your account and turn on **Calendars**.
   - Adding your Google account this way also brings in your Google Calendar and your Google Classroom class calendars.
3. Pick which calendars to show (all of them, if you pick none).

If an event appears both here and through the optional Google connection, it's grouped automatically.

---

## 6. Two-way sync

Two-way sync is off by default for both Google and Apple. When you turn it on:

- **Edit or delete** events from either calendar in the event's detail window. Deleting always asks you to confirm first.
- **Create events** with the **+** button and choose which calendar they go in.
- **Copy Canvas deadlines into a calendar** of your choice, so they show on your phone and watch too. It's best to make a separate calendar such as "Listy" first.
  - Each copy is tagged, so the app only ever updates or removes **its own copies**, never your other events.
  - If a due date changes in Canvas, the copy moves. If an assignment is removed from Canvas, its future copy is removed too. If Canvas can't be reached, copies are left untouched.
  - Submitted assignments aren't copied.
- Changes made in Google Calendar or Apple Calendar appear in the app at the next refresh (every 15 minutes by default, or press ⌘R).
- **How syncing works**: Listy reads all your sources at the same time, every 15 minutes by default, and also right after your Mac wakes up, when the internet comes back, and when you come back to Listy after 10 minutes or more. If one source can't be reached (a Wi-Fi hiccup, AnimoSpace down), its tasks from the last good read stay on your list, Connections says so, and Listy tries again in a minute and a half. When Listy opens, it shows your tasks from the last update straight away while it syncs (saved as `sources-cache.json` in your data folder). If your own tasks were changed on another Mac through iCloud Drive, Listy reads them again when you come back to it.

---

## 7. Appearance and background

In **Settings → General**:

- **School colors**: **DLSU** (green and gold) or **UP** (maroon, forest green and gold). Buttons, highlights, the sidebar and the charts follow your school. Pick it in the first-launch setup or in **Settings → General → School colors**.
- **Appearance**: **Light**, **Dark**, or **Black**. Black is dark mode with true black behind everything, for a high-contrast, extra-dark look.
- **Dashboard background**: pick a solid color (La Salle, Midnight, Slate, Sand, Blush, Sky), a gradient (Animo, Sunset, Ocean, Dusk, Mist, Night), or **Choose your own image…**.
  - The app keeps its own copy of the picture, so it still works if you move or delete the original.
  - Use **Dim** to darken a busy photo, or **Remove image** to go back to plain.
  - Over a background, calendar cards turn slightly see-through so deadlines stay readable.

## 8. Tasks: the kitchen

Pick **Tasks** in the sidebar (the checklist). It works like a restaurant kitchen, where you're the one cooking.

**Three ways to see it.** The first time you open Tasks, Listy asks how you want it; switch any time with the buttons at the top right (or **Settings → General → Tasks page**):
- **Rail**: every task is an order ticket on the kitchen rail (described below).
- **Sticky notes**: every task is a sticky note on a board, in its station's color. Press the check to crumple it onto the spike; right-click for Details, Start cooking, Hold until tomorrow or Void.
- **Rail + notes**: school tasks on the rail, and your own tasks as sticky notes underneath.

**Which courses.** **Courses** (top right) lists every course Listy found in AnimoSpace and your other accounts. Untick one to hide its tasks everywhere: the rail, Today, the widgets and reminders. Your own tasks always show. The first time Listy finds courses (and when a new term brings new ones), it asks you once which to show. It's also in **Settings → General → Courses**.

- **Tickets**: every unfinished task due within your planning window hangs on the rail. That covers assignments, quizzes, exams, discussions and deadlines from email. Events and holidays stay on the Calendar tab.
  - The ticket's paper color matches its station (see below). The top line shows the station and how long is left; under the title are the course and the due time. Click the title for details.
  - The countdown is grey when there's time, gold within three days, orange within a day, and red once it's late (**2d late**).
  - Missed tickets move to the front of the rail. They stay there for three weeks.
  - A ticket that came from several sources says so when their dates disagree.
- **Add a task (+)**: the **+** in the toolbar (or ⌘T), or the Quick add bar on **Today**, adds a task of your own, like a lab report, an org form or a review session.
  - **Quick add** at the top of the form: type it the way you'd say it and the form fills itself in.
    - "FDNACCT quiz fri 3pm" becomes a Quiz for FDNACCT, due Friday at 3:00 PM.
    - "NSTP101 reflection every friday 5pm" becomes a weekly task.
    - "Read chapter 4, no due date" (or "no deadline", "anytime") adds it with no date. It goes to the **No due date** lane.
    - It understands today, tonight, tomorrow, weekdays ("fri", "next mon"), dates ("dec 18", "18 dec", "12/18"), "in 3 days", times ("3pm", "3:30 pm", "15:00", "noon"), repeats ("daily", "weekly", "every 2 weeks", "monthly", "every friday"), your course codes, and your station names and words.
    - A weekday means the next one, counting today. With no time, it's due at 11:59 PM. A time that has already passed today, with no day, means tomorrow.
  - Or fill in the fields yourself: a title, an optional course, one of your stations, a due date and time (or all day, or **No due date**), **Repeat** (Never, Daily, Weekly, Every 2 weeks, Monthly) and a note.
  - **Repeating tasks** show only their next date on the rail, so a weekly task doesn't fill it up; the Calendar shows every date. Each date is done on its own. **Edit** or **Delete** changes the whole series. Monthly repeats keep the same day of the month, using the last day in shorter months.
  - It hangs on the rail in its station's color, shows on the Calendar tab, and counts toward your plates and reminders.
  - Open **Details** to **Edit** or **Delete** it. On the Calendar tab, **+** asks whether you want a new task or a calendar event.
  - Your tasks are saved in `manual-tasks.json`, on this Mac or in your iCloud Drive (Settings → Privacy).
- **Stations** sort the tickets. Each station has its own paper color, and its chip above the rail is the same color. Click a station to see only its tickets, or **All** for everything. The ticket's top line shows its station (**ASSIGNMENT**), and the line under the title shows the course (**FDNECON**).
  - Out of the box: **Exam** (pink), **Quiz** (blue), **Assignment** (white), **Discussion** (green), **Deadline** (yellow) and **Other** (lavender).
  - **Make your own** in **Settings → Stations**:
    - Rename a station, or choose its paper color from the swatches or the color well. Dark colors get white text automatically.
    - Add words that send tasks there, like `lab, practical`. Change the order with the arrows, delete stations you don't use, or **+ Add station**.
    - A ticket goes to the first station, top to bottom, whose name matches its type or whose words appear in its title. Anything else goes to the last station (Other), which you can rename and recolor but not delete.
    - **Restore the default stations** puts the six back.
- **Start cooking** (the flame button): marks a ticket as in progress and shows **Cooking since 3:40 PM** with a little flame; the ✕ next to it stops it. Once a ticket is cooking, the flame becomes a timer button that opens the focus timer for it.
- **Details and notes on the ticket**: tickets show the useful part of each task's description, and your own note. **⋯ → Add a note** (or click the note) to write one.
- **Steps**: break a ticket into smaller pieces in **Details** (for example "Outline", "First draft", "Cite sources", "Submit"). The steps show on the ticket with tick circles and a thin progress bar; tick them right on the ticket.
- **Hold until** (in the **⋯** menu): takes a ticket off the rail until a date you pick: tomorrow, in 3 days, next week, or 2 days before it's due. It comes back on its own.
- **Take off the rail** (in the **⋯** menu): takes a ticket off the rail for good, for things you don't need to act on, like optional readings. Both show **Undo** for a few seconds.
- **Exam heads-up**: tickets for exams show **Review from Tue Dec 15**, then **Review now** once that day comes, and you get a notification that morning. Set how many days before (Off, 1, 2, 3, 5 or 7) and the time in **Settings → General → Exam heads-up**. A ticket counts as an exam when its type is Exam, its station's name has "exam" in it, or its title mentions exam, midterm or finals.
- **Done ✓**: marks it done with a soft bell. The ticket drops off the rail onto the **spike** (the metal rod at the bottom right), and **Done** appears with **Undo** for a few seconds.
- **The spike**: done tickets are pierced onto it, each with a little clink and a DONE stamp; the tag on its base shows how full it is (**4/7**). When the seventh goes on, wherever you pressed Done (here, Today, the desktop, the widget or Siri), a lighter slides in and burns the stack from the bottom up. If you were on another page, it burns when you come back to Tasks. The flame button by the base burns it right away. The tasks stay done (they're still under **Done** in the counter); only the slips burn.
- **Task notes** (on **Today** and your desktop) are tasks too: each one hangs on the rail with a pin mark. **⋯ → Pin to the sticky board** turns one of your own tasks into a note.
- **Details** (click the title, or use the **⋯** menu): opens every source with links back to AnimoSpace, Classroom, the email or the event.
- **The counter** along the bottom:
  - **Done** lists everything you've finished, newest first. **Back to rail** reopens one.
  - **Held** lists held tickets and the ones you took off the rail, with **Back to rail** for each.
  - **Missed** lists everything past due and not done. Mark anything you actually finished as done from there.
- **No due date lane**: at the end of the rail, after a marker, hang the activities with no due date: AnimoSpace work that never shows in its calendar, undated Classroom work, and your own undated tasks. Mark them done whenever you finish.
- **This week** (on **Today**): a ring with done, to do and missed for this week, two weeks, or the term. The range starts from your setup answer. Change it or the term dates in **Settings → General → Task overview**.
- **Done for you**: Classroom work you've turned in is marked done for you, and so is AnimoSpace work you've submitted when you're signed in (or connected with an access token).
- **Sync status** (toolbar): turns into a red warning when a source has a problem. Click it to see each source's status and any starred emails with no date found.

### Task notes: on Today and on your Mac's desktop

Task notes are quick to-dos you can see at a glance. Each one is a task too, so it also hangs on the Tasks rail (with a pin mark).

- **Pick the look** (on Today, the **Sticky | Ticket** switch above the notes; also in the menu bar panel and **Settings → General → Task notes**):
  - **Sticky notes**: soft paper held up with clear tape. Pick one up and the tape peels back and the note swings from your hand; let go and it's taped up again. **Done** pulls the tape off, crumples the note, and its ticket goes on the spike.
  - **Order tickets**: kitchen tickets in their station's color. **Done** burns the ticket away, with a flame and embers.
- **On your desktop**: the same notes also sit on your Mac's desktop, behind your windows (switch it with the window button next to the look, or in the menu bar panel). Drag them anywhere: the note peels off and lifts while you hold it, and sticks where you let go. Listy remembers where each one is.
- **+ Note** (on Today), **New note** (menu bar panel) or right-click a note → **New note** adds one. Type a title on the first line and anything else under it, then click away (or press ⌘Return).
- **Edit**: double-click a note, or the pencil that shows when you point at it.
- **Right-click** for more: **Remind me…** gives it a due date and time (it moves to its date on the rail and you get your usual reminders), **Look**, **Color**, **Open in Listy**, **Take off the board (keep the task)** and **Hide notes on the desktop**.
- Notes are saved with your tasks (`manual-tasks.json`), on this Mac or in your iCloud Drive.

### The focus timer

Click the timer button in the toolbar (⌘K), or the timer button on a ticket that's on the fire. The window turns into a single calm page with just the timer:

- It starts at **50 minutes**. Pick **25**, **50** or **90**, use **−** and **+** for 5 minutes less or more, or type any length from 1 to 240 minutes. Change where it starts in **Settings → General → Focus timer**.
- The ticket you're working on sits at the top as a paper slip. Click it to pick another: your tickets appear as slips in their station colors, grouped into **Started**, **Up next** and **Missed**, each with its countdown, steps done and time focused. Or pick **Nothing in particular**. The slip is locked while the timer runs.
- **Start**, then **Pause**, **+5 min** or **Stop**. The timer keeps running if you go back to the rail or close the window, and the toolbar shows the time left.
- When time's up, a chime plays and a notification arrives. Then **Done**, take **10 more min**, or go **Back**.
- The minutes you focus are logged to the ticket (**Focused 1h 15m**) and to your reports.

### Reports

The **Report** tab has two parts:

- **Daily report**: what you finished today, what's still due, what slipped, how long you focused, and what's due tomorrow. It also arrives as a notification every evening (8:00 PM by default).
- **Weekly shift report**, on the day you chose in setup:
  - **Friday evening** looks back on the work week, Monday to Friday.
  - **Sunday evening** looks back on the entire week, weekend included.
  - **Monday morning** looks forward at the new week: what's due each day, your busiest day and any exams coming.
  - The look-back reports show done, missed, on-time rate, time focused, done by station, your best day, and what to follow up on.
  - The ★ marks your report day; click the other days to peek at them.

Change the report day, turn the daily report on or off, or change its time in **Settings → General → Reports**. Clicking a report notification opens the Report tab.

**Sounds**: short, soft sounds made for Listy play when you finish a task, start cooking, hold, undo, add a task or a note, move a sticky note (peel and stick), put a ticket on the spike and when the lighter burns it, start and finish the focus timer, and when you clear everything due today. Set the volume or turn them off in **Settings → General → Sounds**; **Try a sound** plays each one.

Done tasks, steps, notes, holds, voids, the spike and time focused are saved on your Mac only (`~/Library/Application Support/Listy/completed.json` and `tickets.json`, plus the app's preferences). Nothing is changed in Canvas, Classroom or your calendars.

## 8b. Exam Prep

Pick **Exam Prep** in the sidebar. Every quiz and exam in the next 45 days gets a prep pack, built automatically each time the app reads AnimoSpace:

- **What to expect**: the quiz's time limit, number of questions, attempts and points, plus every sentence from the quiz, the assignment and the announcements that says what's covered ("Coverage: Chapters 5 and 6…").
- **News**: AnimoSpace announcements about it (and, if you connected Gmail, matching emails), newest and most relevant first.
- **Files**: reviewers and files named like the quiz first, then recent lecture files from the course's modules.
- **Recordings**: class recordings posted or linked in the course (Zoom, Microsoft Stream, YouTube, Vimeo, Loom, Panopto, Kaltura, AnimoSpace media, video files).
- **Download all** saves every file into one folder with **Prep sheet.md**, a one-page summary with the date, coverage, news, recordings and file list. **Show in Finder** opens it.
- It also shows when to start reviewing, based on your exam heads-up setting.
- **Get packs ready on their own** (on by default, switch at the top of Exam Prep): once a quiz or exam's review days start (your exam heads-up setting, at least three days before), its pack downloads by itself, once. Everything is ready in the Prep folder when you sit down to study.

## 8c. Sticky notes on your desktop

Pick **Sticky Notes** in the sidebar and turn on **On desktop**. Notes sit on the desktop behind your windows, like the stickies on a real desk, and stay on every Space. Drag one anywhere and resize it. It remembers where you put it.

- **What a note shows**: Up next, Today & tomorrow, Exams countdown, No due date, This week (a progress ring), the focus timer, or your own text.
- **How it looks**: 12 paper colors plus any color you like, as plain paper, a soft gradient, or frosted glass that lets your wallpaper show through; 6 fonts (Rounded, Serif, Typewriter, Handwritten, Marker, Chalk); text size and color; left, center or right alignment; line spacing; bullets (dots, circles, dashes or none); corners, see-through, tilt, plain/lines/grid/dots paper, tape, shadow, a border, a title and an emoji sticker.
- **Where and how big**: on the desktop (behind windows) or always on top, in sizes **S**, **M** or **L**, or drag to any size.
- Choose how many items a note lists (1 to 8) and whether it shows the course and time. If they don't all fit, it shows "+3 more", so nothing is cut off. **Duplicate** a note to try a new look and keep the old one. Right-click a note to change it, hide it or open the app.
- Notes are saved in `notes.json` with the rest of your data.

## 9. Widgets and running in the background

### Running in the background
Under **Settings → General → Running in the background**:

- **Keep running in the menu bar when the window is closed** (on by default). Closing the window doesn't quit. The app keeps syncing on your refresh schedule, and the graduation-cap icon stays in the menu bar.
- **Open at login** starts the app when you log in. It works best with the app in your Applications folder.
- **Hide the Dock icon** makes it a menu-bar-only app. Open the window from the menu bar panel.
- **Deadline reminders**: Off, 1 hour before, 1 day before, or both. These are notifications for tasks you haven't finished. macOS asks for permission the first time you open the app, because reports, exam heads-ups and the timer bell are notifications too.

### Menu bar panel
Click the graduation-cap icon in the menu bar. It shows a number when tasks are due in the next 24 hours.
- The panel shows your Done, Pending and Missed counts and the next six tickets, each with a checkbox that marks it done.
- It has buttons to refresh, open the app, open Settings, or quit.
- It works in both builds.

### Desktop and Notification Center widgets
- **Small**: tasks still to do, a progress bar and the next deadline.
- **Medium**: the three counts plus the next three tasks.
- **Large**: counts, the next tasks and anything missed.

The medium and large widgets are **interactive**: click the ○ next to a ticket to mark it done without opening the app. The widget updates right away, and the app picks it up within a few seconds (or the next time it opens). Clicking anywhere else opens the app. The widgets update after every sync and every tick, and refresh on their own about every 15 minutes, while the app is running in the background.

macOS only loads widgets from apps signed in Xcode with a team, so widgets need the Xcode build:

1. Install Xcode from the App Store, then XcodeGen: `brew install xcodegen` (needs Homebrew).
2. In the `Listy` folder, run `xcodegen generate`, then `open Listy.xcodeproj`.
3. In Xcode, select each of the two targets (**Listy** and **ListyWidget**). Under **Signing & Capabilities**, choose your **Team**. A free Apple ID works: add it in Xcode → Settings → Accounts.
4. Press **Run**. To keep a copy, use **Product → Archive**, or copy the built app to Applications.
5. On the desktop, right-click and choose **Edit Widgets**, or open Notification Center and click **Edit Widgets**. Search for **Listy** and add a size.

The two parts share data through an App Group named `<your team ID>.listy`, which Xcode sets up from the included entitlements. If you also used the script build before, settings are kept, but the Xcode build may ask you to re-enter Keychain items once, such as the feed link and Google secret.

### Siri and Shortcuts

Say or type these to Siri, or find them in the Shortcuts app and Spotlight:

- **"Add a task in Listy"**: Siri asks what you need to do, and you answer the Quick add way ("FDNACCT quiz Friday 3pm").
- **"What's next in Listy"**: the next ticket due, and how many are on the rail and missed.
- **"Mark my next task done in Listy"** (or the old "Serve my next ticket in Listy"): marks the task you're cooking, or the next one due, as done.
- **"Start a focus timer in Listy"** (or **"Get cooking in Listy"**): starts the focus timer for the ticket on the fire.

Siri phrases and the widget's done buttons need the **Xcode build** (see above). Xcode processes the App Intents that make them work; the script build leaves them out.

## Privacy and safety

**Where your data is kept** (Settings → Privacy):
- **This Mac only** (the default): `~/Library/Application Support/Listy`, in a folder only your user can open.
- **iCloud Drive**: `iCloud Drive/Listy`, synced through your own Apple account, like any file in iCloud Drive. Switching moves your files for you.
- **Exam Prep downloads** go to `Documents/Listy Prep` (or `iCloud Drive/Listy/Prep packs`).
- AnimoSpace announcements and file lists are kept **in memory only**. Only the prep files you choose to download are saved.
- Sign-ins, tokens, the client secret and feed links are stored together in one **Keychain** item. After an update, macOS may ask once for your Mac's password so the new version can read it: press **Always Allow**.

**What leaves your Mac**: only requests to AnimoSpace (`dlsu.instructure.com` or your school's address), Google's APIs if you connect them, and your Mac's own Calendar database. No analytics, no tracking, no crash reporting. Nothing is ever uploaded to GitHub or anywhere else. The GitHub project holds only the app's code. Its `.gitignore` blocks data files, and a check fails the build if one is ever added.

**The beta's update check**: about every six hours, the beta downloads one small signed file, `status.json`, from this project's GitHub releases. It says which version is the newest, which versions may still open, and which invites were switched off. Listy sends nothing about you or your tasks; like any download, GitHub sees your IP address.

**Start fresh**: **Settings → Privacy → Delete all my data from this Mac…** removes your tasks, ticks, steps, sticky notes and every sign-in the app saved. Disconnecting Google also revokes the app's access on Google's side.

## Beta testers and the admin

Listy is in beta, for invited testers only. There are two separate ways in.

**Testers**
- Copy the whole message you were sent and press **Paste** in Listy. That's it: Listy finds the invite in the message. You do it once for each version.
- **Each update comes with a new invite.** When an update is out, older versions may stop opening: Listy then shows **There's a new Listy** with a download button. Install it and ask for its invite.
- Listy checks for updates at least every 3 days, so it needs the internet now and then. Offline for longer, it asks you to connect.
- Your invite is personal. Please don't share it, the app or screenshots of unreleased features.
- To see who's signed in, or to sign out, click the **BETA** badge at the top of the sidebar.

**The admin (VeinThrall)**
- **Listy Admin** (built with private draft releases as `Listy-Admin.zip`; it used to be called Listy Codes) opens with Touch ID or your Mac's password, and locks itself when your screen locks. Keep it on your own Mac.
- **Open Listy as admin** signs you in to Listy. You never need an invite: your pass opens every version, works offline, and is signed for your Mac only, so a copy of it is useless anywhere else. After that, **Admin sign-in** at the bottom of Listy's first screen (Touch ID again) lets you back in.
- **Invite a tester**: type their name and press **Make invite**. The message, with the download link, three steps and their invite, is copied for you to paste to them. The switch beside a name turns an invite off.
- Your signing key is made on your Mac and kept in its Keychain. Use **Back up…** and keep that file somewhere private. Listy only contains the matching public half (`Support/access-public-key.txt`), which can check invites but can't make them.
- For each update: bump `ListyRelease` in `Support/Info.plist` (for example `1.2.0-beta.2`), take out `ListyAlsoOpensWith`, build, and make new invites. Then **Save update notice** with the newest and the oldest version that may open (it's saved in **Documents → Project Listy**), put it in `access/status.json` and run **Publish access notice**.

**What this protects, honestly**: invites can't be forged without your private key, an invite only opens its own version and can never pass for the admin's, and old versions can be stopped. No app on someone else's computer can be made impossible to copy or crack; this raises the bar a lot, it doesn't make it impossible. The bigger protection is the code itself: while this GitHub repository is public, anyone can read and download the source. Make the repository private to keep the code to yourself (GitHub's free Macs for private repositories have a monthly limit).

## Known limits

- Calendar feeds (the Canvas feed, the Google secret address) don't expand repeating events. Canvas due dates don't repeat, so this mainly affects repeating class events.
- With the Canvas feed link (instead of signing in), the app can't see what you've submitted, activities with no due date, or Exam Prep material.
- Exam Prep finds files and recordings that are posted on AnimoSpace or linked from it. Recordings on Zoom or Stream open in your browser rather than downloading.
- Gmail date finding is a best effort for emails that aren't from Canvas. Check the original email for anything important. Each item links to it.
- Canvas notification emails don't include a year, so the app assumes the nearest one.

## Checks

Nothing is published until it passes on real Macs. Every change goes through the GitHub build, which:

1. runs the app's tests (`swift test`) and builds one app for Apple silicon and Intel;
2. on **macOS 15 (Apple silicon)**, **macOS 15 (Intel)** and **macOS 26 (Apple silicon)**, runs `scripts/verify-mac.sh`, which
   - opens and verifies the .dmg, and inspects the app the way macOS does (Info.plist, version, icon, privacy manifest, signature, both processor types, macOS 14 minimum, Apple-only frameworks),
   - installs it, runs its built-in self-test (more than 180 checks) three times, and opens it three times, checking that its window appears, that it keeps running, and that it quits cleanly with no crash reports,
   - opens every screen with sample data, checks that sticky notes reach the desktop, and that sample data never touches your real data folder,
   - installs, updates and removes it with the one-file installer, checking the Dock icon, Desktop shortcut and disk image;
3. publishes the release only if every check passed on every Mac.

You can run the self-test yourself: `"/Applications/Listy.app/Contents/MacOS/Listy" --self-test`. It changes nothing on your Mac. To look around with sample data and no accounts: `open -n "/Applications/Listy.app" --args --demo`.

## Project layout

```
Install Listy.command    double-click to build and install
Uninstall Listy.command  double-click to remove the app and its data
.github/workflows/release.yml      builds and checks the .dmg on three Macs, then publishes it
.github/workflows/ui-preview.yml   screenshots of every screen, for design review
scripts/                           build-app, make-dmg, make-installer, verify-mac, screenshots
Package.swift, project.yml         Swift package and the XcodeGen spec (app + widget)
Sources/Listy/
  App.swift            app, windows, menu bar, commands
  RootView.swift       sidebar and pages
  Theme.swift          colors, spacing, cards, buttons: the one look used everywhere
  TodayView.swift      Today page and Quick add bar
  Board.swift          task notes on Today (notes that are tasks)
  Desk.swift           your tasks on the desktop: sticky notes, the rail, the spike, Undo
  Carry.swift          paper in your hand: how it bends and swings, once per screen refresh
  Tape.swift           the tape on sticky notes and its peel
  Printer.swift, Receipt.swift  the receipt printer, and receipts torn off it
  Burn.swift           burning paper
  DeskNotes.swift      what a task note looks like, and typing on it
  Rail.swift           Tasks: ticket rail, stations, counter
  Spike.swift          the order spike, the lighter and the kitchen pass
  Access.swift         signing in: a tester's invite, or the admin's Touch ID; the update check
  Vault.swift          sign-ins and keys, together in one Keychain item
  CalendarViews.swift  week and month grids
  PrepView.swift       Exam Prep page
  Prep.swift           gathers news, coverage, files and recordings; Download all
  CanvasSession.swift  AnimoSpace sign-in (Keychain), quiet renewal
  CanvasLibrary.swift  reads courses, quizzes, modules, files, announcements, undated work
  CanvasClient.swift   AnimoSpace API, feed and token
  StickyNotes.swift    desktop sticky notes: model, styles, windows, drawing
  NotesView.swift      Sticky Notes page and style inspector
  ConnectionsView.swift Connections page (AnimoSpace, calendars, Gmail/Classroom, privacy)
  Storage.swift        where your data lives: this Mac or your iCloud Drive
  Kitchen.swift        shared lists (open, today, exams, no due date) for every screen
  Cook.swift           focus timer
  Reports.swift        daily and weekly shift reports
  Onboarding.swift     first-launch setup: two screens
  SettingsViews.swift  Settings (General, Notifications, Stations, Accounts, Privacy, Advanced)
  SyncEngine.swift     refresh, grouping, two-way sync
  Classroom.swift, Gmail.swift, GoogleAuth.swift, GoogleCalendar.swift, AppleCalendar.swift, ICS.swift
  Models.swift, Support.swift, Tasks.swift, ManualTasks.swift, QuickAdd.swift, Stations.swift
  Background.swift, Siri.swift, Sounds.swift, Appearance.swift, DetailViews.swift, WidgetSnapshot.swift
  Demo.swift           sample data for --demo (a throwaway folder; reads no accounts)
  SelfTest.swift       the built-in --self-test
Sources/ListyAccess/      invites, the admin's pass and the signed update notice (shared by Listy and Listy Admin)
Sources/ListyAdmin/       Listy Admin: makes invites and signs the admin in (for the admin's own Mac)
Widget/ListyWidget.swift  desktop and Notification Center widget
Support/                  Info.plists, entitlements, privacy manifest, icon, and the 20 interface sounds (Sounds/, made by scripts/make-sounds.py)
Tests/ListyTests/ swift test
```
