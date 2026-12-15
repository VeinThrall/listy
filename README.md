# Animo Deadlines for Mac

A native macOS app that puts your AnimoSpace (Canvas) assignments and exams, Google Classroom classwork, Gmail deadlines, Google Calendar and Apple Calendar in one place:

- An **Orders** tab: your tasks hang as kitchen tickets on a rail. **Fire** the ones you're working on and **Serve** them when they're done
  - **Steps** inside a ticket, **Hold** and **Void**, **Quick add** ("FDNACCT quiz fri 3pm") and **repeating tasks**
- **Get cooking**: a full-page focus timer, 50 minutes by default, any length you like
- A **Calendar** tab with week and month views of everything combined
- A **Report** tab: a short **daily report** and a **weekly shift report** on the day you choose (Friday, Sunday or Monday)
- **Exam heads-up**: a reminder to start reviewing a few days before each exam
- **Duplicate grouping**: the same exam from Canvas, an email and your calendar shows once, with every source kept and linked
- **Links back** to the original assignment, email or event
- All times in **Asia/Manila** (changeable in Settings → General)
- **Two-way sync** with Google Calendar and Apple Calendar (off until you turn it on)
- A **menu bar** list of what's next
- A **setup quiz** the first time you open it
- **The spike** (bottom left) for everything you've served, and a **Missed** list (bottom right)
- **Goal plates** in the toolbar: served, pending and missed for this week, two weeks, or the term
- **Light, Dark and Black** appearance, plus your own dashboard background
- **Interactive widgets** for the desktop and Notification Center (serve a ticket without opening the app), a **menu bar panel**, and **background syncing with reminders**
- **Siri and Shortcuts**: "Add a task in Animo Deadlines", "What's next in Animo Deadlines" and more

It talks to each service directly from your Mac. It doesn't use Claude or any other server in between. Your tokens and secrets are kept in the macOS Keychain.

---

## 1. Install

Pick whichever fits. All three give you the same app (widgets and Siri are covered in section 9).

### Easiest: download the .dmg

If someone has set up the GitHub build (below) and shared a link:

1. Download **Animo-Deadlines.dmg** and open it.
2. Drag **Animo Deadlines** onto the **Applications** folder next to it.
3. Open it from Applications. The setup quiz starts.

If macOS says it can't check the app for malicious software, right-click it, choose **Open**, then **Open** again. You only do this once. On macOS 15 Sequoia, try to open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. A notarized build (see below) skips this step.

### One file: Install Animo Deadlines.command

The single installer file has the whole app packed inside. Send it to anyone with a Mac (macOS 14 Sonoma or later):

1. Open **Terminal** (press ⌘ Space, type `Terminal`, press Return).
2. Type `bash ` (with a space after it), drag **Install Animo Deadlines.command** into the Terminal window, and press Return.
3. If Apple asks to install the **Command Line Tools**, click **Install**, wait for it to finish (about 10 minutes), then repeat step 2.
4. Wait 3 to 5 minutes while it builds.
5. It asks where you want shortcuts: **Dock and Desktop**, **Desktop only** or none. The app is also in Launchpad and Spotlight (⌘ Space, type *Animo*).
6. The app opens and the setup quiz starts. A disk image, **Animo Deadlines.dmg**, is also saved on your Desktop for copying the app to another Mac.

If the build stops, the installer tries once more from a clean start, then copies the real error lines to your clipboard and saves the full log on your Desktop as **Animo Deadlines build log.txt**. Paste the copied errors into your chat with Claude.

Run the same file again to update the app (your settings and tasks stay) or to remove it. To make a fresh installer after changing the code, run `./scripts/make-installer.sh`; the GitHub build makes one too.

### From the project folder: double-click the installer

1. Unzip **AnimoDeadlines-mac.zip**.
2. In the folder, double-click **Install Animo Deadlines.command**. (If macOS blocks it, right-click it, choose **Open**, then **Open**.)
3. A Terminal window shows the progress. The installer:
   - checks that you have macOS 14 Sonoma or later,
   - installs Apple's free Command Line Tools if they're missing (Apple shows a window; click **Install**, wait about 10 minutes, then double-click the installer again),
   - checks Swift (5.9 or later), the Xcode license and free disk space (about 1.5 GB),
   - builds the app (3 to 5 minutes the first time),
   - puts it in **Applications**, adds it to Launchpad and Spotlight, and offers a Dock icon and a Desktop shortcut,
   - saves **Animo Deadlines.dmg** on your Desktop and opens the app.

No Xcode needed. To update later, double-click the installer again; your settings and tasks stay. **Uninstall Animo Deadlines.command** removes the app, its Dock icon and Desktop shortcut, and everything it saved on your Mac.

A disk image made on your own Mac isn't signed by Apple, so on another Mac it gets the right-click → **Open** prompt described above. The GitHub build can be signed and notarized.

### Make a download link with GitHub (no Mac needed)

GitHub can build the app on its own Macs, for free:

1. Create a repository on github.com and upload this folder to it (the **.github** folder included).
2. Go to the **Actions** tab, choose **Build Mac app**, then **Run workflow**.
3. In about 10 minutes, open the finished run and download **Animo-Deadlines** under Artifacts. Inside is the .dmg, for Apple silicon and Intel Macs.
4. To get a link you can share, create a release instead: add a tag like `v1.0` (on GitHub: **Releases → Draft a new release → Choose a tag → v1.0 → Publish**). The .dmg is attached to the release when the build finishes.

The tests run first, so a broken build never gets published.

**No security prompt at all:** with a paid Apple Developer account ($99 a year), add the six secrets listed at the top of `.github/workflows/release.yml`. The app is then signed with your Developer ID and notarized by Apple, so it opens with a plain double-click.

### Build it by hand

```bash
cd AnimoDeadlines
./scripts/build-app.sh      # makes build/Animo Deadlines.app
./scripts/make-dmg.sh       # optional: makes build/Animo-Deadlines.dmg
swift test                  # optional: about 200 checks of parsing, grouping, dates, colors and settings
```

You need macOS 14 or later and Xcode or the Command Line Tools (`xcode-select --install`). Build with the script rather than running from Xcode: the script adds the Info.plist that macOS requires before an app can ask for Calendar access.

If a build stops with an error, copy the first line that says `error:` (file name and line number included) and send it to me to fix.

---

## 2. The setup quiz

The first time you open the app, a short quiz appears:

1. **Where do your deadlines live?** Pick any of AnimoSpace, Google Classroom, Gmail, Google Calendar and Apple Calendar.
2. **Which Google account?** If it's your DLSU account, the app tells you what to do if the school blocks it.
3. **Have you made a Google OAuth client before?** If not, the connect screen shows each step.
4. **May the app change your calendars?** Read-only, two-way sync, or two-way sync plus copying Canvas deadlines.
5. **How far ahead do you want to plan?** This week, two weeks, or the whole term (you enter the term's start and end dates). This sets your deadline list and the task overview.
6. **When should your weekly shift report arrive?**
   - **Friday evening**: a look back on the work week, Monday to Friday.
   - **Sunday evening**: a look back on the entire week, weekend included.
   - **Monday morning**: a look forward at the new week ahead.
   - You can also turn on a short **daily report** every evening.

The app sets itself up from your answers, then lets you connect each account right in the quiz: paste your Canvas calendar feed link (or an access token, if your school allows them) and test it, sign in to Google, and allow Calendar access. Anything you skip can be finished in Settings. To take the quiz again, go to **Settings → General → Take the setup quiz again**.

---

## 3. Connect AnimoSpace (Canvas)

There are two ways to connect, and you choose under **Settings → Canvas → Connect with**, or on the quiz's Connect Canvas screen.

### Calendar feed link (recommended, and the default)
DLSU's AnimoSpace doesn't let students create access tokens, so this is the way for DLSU students. It also works at any school that uses Canvas.

1. In Canvas, open **Calendar**.
2. At the bottom right of the calendar, click **Calendar Feed** and copy the link. It looks like `https://dlsu.instructure.com/feeds/calendars/user_….ics`.
3. Paste it into the app and click **Test connection**.

**What the feed includes**
- Every assignment and quiz due date, plus course calendar events, labelled with the course code (for example FDNACCT).
- Each item links straight to the assignment page.

**What it doesn't include**
- Whether you've submitted something. Tick tasks off in the app as you finish them (see section 7).
- Announcements. Canvas notification emails in Gmail fill this gap, along with due date changes, and are grouped with the matching item automatically.

### Access token (for schools that allow it)
Students at other schools whose Canvas allows personal tokens can use one instead:

1. In Canvas, go to **Account → Settings**.
2. Under **Approved Integrations**, click **+ New Access Token**, name it "Animo Deadlines", and generate it.
3. In the app, choose **Access token**, enter your school's Canvas address (for example `https://your-school.instructure.com`), paste the token, and test it.

A token reads your planner, so assignments you've submitted are ticked off automatically.

The feed link and the token are both stored in your Mac's Keychain. Treat them like passwords: anyone who has one can see your Canvas calendar or coursework.

---

## 4. Connect Google Classroom, Gmail and Google Calendar

Google requires each app to have its own OAuth client. Because this is your personal app, you make one in your own Google Cloud project. This is free and takes about 10 minutes.

1. Go to <https://console.cloud.google.com/> and create a project, for example "Animo Deadlines".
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

## 5. Connect Apple Calendar

**Settings → Apple Calendar** → turn it on → **Allow Calendar access**, and approve the macOS prompt.

This includes everything in the Calendar app: iCloud, Exchange, subscribed calendars, and Google if you added it there. If an event appears both here and through the Google connection, it's grouped automatically. Tick specific calendars, or leave all of them unticked to show everything.

---

## 6. Two-way sync

Two-way sync is off by default for both Google and Apple. When you turn it on:

- **Edit or delete** events from either calendar in the event's detail window. Deleting always asks you to confirm first.
- **Create events** with the **+** button and choose which calendar they go in.
- **Copy Canvas deadlines into a calendar** of your choice, so they show on your phone and watch too. It's best to make a separate calendar such as "Animo Deadlines" first.
  - Each copy is tagged, so the app only ever updates or removes **its own copies**, never your other events.
  - If a due date changes in Canvas, the copy moves. If an assignment is removed from Canvas, its future copy is removed too. If Canvas can't be reached, copies are left untouched.
  - Submitted assignments aren't copied.
- Changes made in Google Calendar or Apple Calendar appear in the app at the next refresh (every 15 minutes by default, or press ⌘R).

---

## 7. Appearance and background

In **Settings → General**:

- **Appearance**: **Light**, **Dark**, or **Black**. Black is dark mode with true black behind everything, for a high-contrast, extra-dark look.
- **Dashboard background**: pick a solid color (La Salle, Midnight, Slate, Sand, Blush, Sky), a gradient (Animo, Sunset, Ocean, Dusk, Mist, Night), or **Choose your own image…**.
  - The app keeps its own copy of the picture, so it still works if you move or delete the original.
  - Use **Dim** to darken a busy photo, or **Remove image** to go back to plain.
  - Over a background, calendar cards turn slightly see-through so deadlines stay readable.

## 8. Orders: the ticket rail

The main window has three tabs at the top: **Orders**, **Calendar** and **Report**.

**Orders** works like a restaurant kitchen's ticket rail:

- **Tickets**: every unfinished task due within your planning window hangs on the rail. That covers assignments, quizzes, exams, discussions and deadlines from email. Events and holidays stay on the Calendar tab.
  - The ticket's paper color matches its station (see below). Where it came from is printed on the ticket as **FROM CANVAS + GMAIL**.
  - The badge at the top right counts down: green **DUE 4D**, amber within 24 hours, red **LATE 2D** once it's past due.
  - Missed tickets get a red **MISSED** stamp and move to the front of the rail. They stay there for three weeks.
  - Exams and quizzes are marked **RUSH**. A ticket that came from several sources lists them all, and flags it when their dates disagree.
- **Add a task (+)**: the **+** in the toolbar (or ⌘N) adds a task of your own, like a lab report, an org form or a review session.
  - **Quick add** at the top of the form: type it the way you'd say it and the form fills itself in.
    - "FDNACCT quiz fri 3pm" becomes a Quiz for FDNACCT, due Friday at 3:00 PM.
    - "NSTP101 reflection every friday 5pm" becomes a weekly task.
    - It understands today, tonight, tomorrow, weekdays ("fri", "next mon"), dates ("dec 18", "18 dec", "12/18"), "in 3 days", times ("3pm", "3:30 pm", "15:00", "noon"), repeats ("daily", "weekly", "every 2 weeks", "monthly", "every friday"), your course codes, and your station names and words.
    - A weekday means the next one, counting today. With no time, it's due at 11:59 PM. A time that has already passed today, with no day, means tomorrow.
  - Or fill in the fields yourself: a title, an optional course, one of your stations, a due date and time (or all day), **Repeat** (Never, Daily, Weekly, Every 2 weeks, Monthly) and a note.
  - **Repeating tasks** show only their next date on the rail, so a weekly task doesn't fill it up; the Calendar shows every date. Each date is served on its own. **Edit** or **Delete** changes the whole series. Monthly repeats keep the same day of the month, using the last day in shorter months.
  - It hangs on the rail in its station's color, marked **FROM YOU**, shows on the Calendar tab, and counts toward your plates and reminders.
  - Open **Details & links** to **Edit** or **Delete** it. On the Calendar tab, **+** asks whether you want a new task or a calendar event.
  - Your tasks are saved in `manual-tasks.json` on this Mac only.
- **Stations** sort the tickets. Each station has its own paper color, and its chip above the rail is the same color. Click a station to see only its tickets, or **All** for everything. The ticket header reads like **#014 · ASSIGNMENT**, and the line under it shows the course (**FDNECON**).
  - Out of the box: **Exam** (pink), **Quiz** (blue), **Assignment** (white), **Discussion** (green), **Deadline** (yellow) and **Other** (lavender).
  - **Make your own** in **Settings → Stations**:
    - Rename a station, or choose its paper color from the swatches or the color well. Dark colors get white text automatically.
    - Add words that send tasks there, like `lab, practical`. Change the order with the arrows, delete stations you don't use, or **+ Add station**.
    - A ticket goes to the first station, top to bottom, whose name matches its type or whose words appear in its title. Anything else goes to the last station (Other), which you can rename and recolor but not delete.
    - **Restore the default stations** puts the six back.
- **Fire**: marks a ticket as in progress. It shows **ON THE FIRE** with the time you started; the ✕ on that strip takes it off. Once a ticket is on the fire, its button becomes **GET COOKING ▸**, which opens the focus timer for it.
- **Steps**: break a ticket into smaller pieces in **Details** (for example "Outline", "First draft", "Cite sources", "Submit"). The steps show on the ticket with checkboxes and a progress bar; tick them right on the ticket.
- **Hold**: takes a ticket off the rail until a date you pick: tomorrow, in 3 days, next week, or 2 days before it's due. It comes back on its own.
- **Void**: takes a ticket off the rail for good, for things you don't need to act on, like optional readings. Both show **Undo** for a few seconds.
- **Exam heads-up**: tickets for exams show **HEADS-UP · REVIEW FROM TUE DEC 15**, then **REVIEW NOW** once that day comes, and you get a notification that morning. Set how many days before (Off, 1, 2, 3, 5 or 7) and the time in **Settings → General → Exam heads-up**. A ticket counts as an exam when its type is Exam, its station's name has "exam" in it, or its title mentions exam, midterm or finals.
- **Serve ✓**: marks it done. The ticket leaves the rail, and **Order up!** appears with **Undo** for a few seconds.
- **Details & links**: opens every source with links back to AnimoSpace, Classroom, the email or the event.
- **The counter** along the bottom:
  - **Served** (left) opens the spike, everything you've served, newest first. **Back to rail** reopens one.
  - **Next up** (middle) shows the next ticket due.
  - **Held** lists held and voided tickets, with **Back to rail** for each.
  - **Missed** (right) lists everything past due and not served. Serve anything you actually finished from there.
- **Goal plates** (toolbar): one dot per task in your range. Filled green means served, a red ring means missed, a grey ring means pending. Click for the full counts and the Week / 2 Weeks / Term switch. The range starts from your setup quiz answer, and you can change it or the term dates in **Settings → General → Task overview**.
- **Automatic serves**: Classroom work you've turned in is served for you, and so is Canvas work you've submitted when you connect with an access token.
- **Sync status** (toolbar): turns into a red warning when a source has a problem. Click it to see each source's status and any starred emails with no date found.

### Get cooking: the focus timer

Click **Get cooking** in the toolbar (⌘K), or **GET COOKING ▸** on a ticket that's on the fire. The window turns into a single page with just the timer:

- It starts at **50 minutes**. Pick **25**, **50** or **90**, use **−** and **+** for 5 minutes less or more, or type any length from 1 to 240 minutes. Change where it starts in **Settings → General → Focus timer**.
- The ticket you're working on sits at the top as a paper slip. Click it to pick another: your tickets appear as slips in their station colors, grouped into **On the fire**, **Up next** and **Missed**, each with its due badge, steps done and time cooked. Or pick "Nothing in particular". The slip is locked while the timer runs.
- **Start cooking**, then **Pause**, **+5 min** or **Stop**. The timer keeps running if you go back to the rail or close the window, and the toolbar shows the time left.
- When time's up, a bell rings and a notification arrives. Then **Serve ticket ✓**, take **Another 10 min**, or go back to the rail.
- The minutes you cook are logged to the ticket (**COOKED 1H 15M**) and to your reports.

### Reports

The **Report** tab has two parts:

- **Daily report**: what you served today, what's still due, what slipped, how long you cooked, and what's due tomorrow. It also arrives as a notification every evening (8:00 PM by default).
- **Weekly shift report**, on the day you chose in the setup quiz:
  - **Friday evening** looks back on the work week, Monday to Friday.
  - **Sunday evening** looks back on the entire week, weekend included.
  - **Monday morning** looks forward at the new week: what's due each day, your busiest day and any exams coming.
  - The look-back reports show served, missed, on-time rate, time cooked, serves by station, your best day, and what to follow up on.
  - The ★ marks your report day; click the other days to peek at them.

Change the report day, turn the daily report on or off, or change its time in **Settings → General → Reports**. Clicking a report notification opens the Report tab.

**Sounds**: serving a ticket rings a bell, firing one clicks and undoing pops. The sounds are built into macOS and follow your Mac's alert volume. Turn them off in **Settings → General → Sound → Sound effects**.

Serves, steps, holds, voids and time cooked are saved on your Mac only (`~/Library/Application Support/AnimoDeadlines/completed.json` and `tickets.json`, plus the app's preferences). Nothing is changed in Canvas, Classroom or your calendars.

## 9. Widgets and running in the background

### Running in the background
Under **Settings → General → Running in the background**:

- **Keep running in the menu bar when the window is closed** (on by default). Closing the window doesn't quit. The app keeps syncing on your refresh schedule, and the graduation-cap icon stays in the menu bar.
- **Open at login** starts the app when you log in. It works best with the app in your Applications folder.
- **Hide the Dock icon** makes it a menu-bar-only app. Open the window from the menu bar panel.
- **Deadline reminders**: Off, 1 hour before, 1 day before, or both. These are notifications for tasks you haven't served. macOS asks for permission the first time you open the app, because reports, exam heads-ups and the timer bell are notifications too.

### Menu bar panel
Click the graduation-cap icon in the menu bar. It shows a number when tasks are due in the next 24 hours.
- The panel shows your Served, Pending and Missed counts and the next six tickets, each with a checkbox that serves it.
- It has buttons to refresh, open the app, open Settings, or quit.
- It works in both builds.

### Desktop and Notification Center widgets
- **Small**: tasks still to do, a progress bar and the next deadline.
- **Medium**: the three counts plus the next three tasks.
- **Large**: counts, the next tasks and anything missed.

The medium and large widgets are **interactive**: click the ○ next to a ticket to serve it without opening the app. The widget updates right away, and the app picks up the serve within a few seconds (or the next time it opens). Clicking anywhere else opens the app. The widgets update after every sync and every tick, and refresh on their own about every 15 minutes, while the app is running in the background.

macOS only loads widgets from apps signed in Xcode with a team, so widgets need the Xcode build:

1. Install Xcode from the App Store, then XcodeGen: `brew install xcodegen` (needs Homebrew).
2. In the `AnimoDeadlines` folder, run `xcodegen generate`, then `open AnimoDeadlines.xcodeproj`.
3. In Xcode, select each of the two targets (**AnimoDeadlines** and **AnimoDeadlinesWidget**). Under **Signing & Capabilities**, choose your **Team**. A free Apple ID works: add it in Xcode → Settings → Accounts.
4. Press **Run**. To keep a copy, use **Product → Archive**, or copy the built app to Applications.
5. On the desktop, right-click and choose **Edit Widgets**, or open Notification Center and click **Edit Widgets**. Search for **Animo Deadlines** and add a size.

The two parts share data through an App Group named `<your team ID>.animodeadlines`, which Xcode sets up from the included entitlements. If you also used the script build before, settings are kept, but the Xcode build may ask you to re-enter Keychain items once, such as the feed link and Google secret.

### Siri and Shortcuts

Say or type these to Siri, or find them in the Shortcuts app and Spotlight:

- **"Add a task in Animo Deadlines"**: Siri asks what you need to do, and you answer the Quick add way ("FDNACCT quiz Friday 3pm").
- **"What's next in Animo Deadlines"**: the next ticket due, and how many are on the rail and missed.
- **"Serve my next ticket in Animo Deadlines"**: serves the ticket on the fire, or the next one due.
- **"Get cooking in Animo Deadlines"**: starts the focus timer for the ticket on the fire.

Siri phrases and the widget's serve buttons need the **Xcode build** (see above). Xcode processes the App Intents that make them work; the script build leaves them out.

## Privacy and safety

- Connections go only to `dlsu.instructure.com`, Google's APIs (Classroom, Gmail, Calendar), and your Mac's own Calendar database.
- Tokens, the client secret and feed links are stored in the **Keychain**. Other settings are stored in the app's preferences.
- Disconnecting Google also revokes the app's access on Google's side.

## Known limits

- Calendar feeds (the Canvas feed, the Google secret address) don't expand repeating events. Canvas due dates don't repeat, so this mainly affects repeating class events.
- The Canvas feed can't show which assignments you've submitted, so tick them off yourself.
- Gmail date finding is a best effort for emails that aren't from Canvas. Check the original email for anything important. Each item links to it.
- Canvas notification emails don't include a year, so the app assumes the nearest one.

## Checks

Nothing is published until it passes on real Macs. Every change goes through the GitHub build, which:

1. runs the app's tests (`swift test`, 42 tests) and builds one app for Apple silicon and Intel;
2. on **macOS 15 (Apple silicon)**, **macOS 15 (Intel)** and **macOS 26 (Apple silicon)**, runs `scripts/verify-mac.sh`, which
   - opens and verifies the .dmg, and inspects the app the way macOS does (Info.plist, version, icon, privacy manifest, signature, both processor types, macOS 14 minimum, Apple-only frameworks),
   - installs it, runs its built-in self-test (137 checks) three times, and opens it three times, checking that its window appears, that it keeps running, and that it quits cleanly with no crash reports,
   - installs, updates and removes it with the one-file installer, checking the Dock icon, Desktop shortcut and disk image;
3. publishes the release only if every check passed on every Mac.

You can run the self-test yourself: `"/Applications/Animo Deadlines.app/Contents/MacOS/AnimoDeadlines" --self-test`. It changes nothing on your Mac.

## Project layout

```
Install Animo Deadlines.command    double-click to build and install
Uninstall Animo Deadlines.command  double-click to remove the app and its data
.github/workflows/release.yml      builds the .dmg on GitHub (optionally signed and notarized)
scripts/build-app.sh               builds the .app
scripts/make-dmg.sh                packs it into a .dmg
scripts/make-installer.sh          makes the one-file installer
Package.swift
Sources/AnimoDeadlines/
  App.swift            app, windows, menu bar
  ContentView.swift    window, Orders / Calendar tabs, toolbar
  Rail.swift           ticket rail, stations, counter, goal plates
  Sounds.swift         serve / fire / undo sound effects
  Stations.swift       your stations, their colors, Settings → Stations
  QuickAdd.swift       Quick add parser, repeat rules
  Cook.swift           Get cooking focus timer and its page
  Reports.swift        daily and weekly shift reports, the Report tab
  Siri.swift           Siri and Shortcuts (App Intents)
  ManualTasks.swift    tasks you add with +, and the New task form
  CalendarViews.swift  week and month grids
  DetailViews.swift    item details, event editor
  SettingsViews.swift  Canvas / Google / Apple / General settings
  SyncEngine.swift     refresh, grouping, two-way sync, Canvas copies
  Onboarding.swift     first-launch setup quiz
  Appearance.swift     Light/Dark/Black, backgrounds
  Tasks.swift          served / fired state, overview, spike and missed lists
  Background.swift     keep running, login item, reminders, menu bar panel
  WidgetSnapshot.swift data shared with the widget
Widget/AnimoWidget.swift desktop / Notification Center widget
project.yml          XcodeGen spec for the app + widget build
Support/App-Info.plist, Widget-Info.plist, *.entitlements   Xcode build files
Support/PrivacyInfo.xcprivacy   Apple privacy manifest (no tracking, no data collected)
Support/Icon/AppIcon.icns      app icon (AppIcon.svg is its source)
Tests/AnimoDeadlinesTests/     swift test
  CanvasClient.swift   Canvas planner API + feed
  Classroom.swift      Google Classroom API
  Gmail.swift          Gmail API + date finding
  GoogleAuth.swift     OAuth (PKCE + loopback), token refresh
  GoogleCalendar.swift Calendar API read/write
  AppleCalendar.swift  EventKit read/write
  ICS.swift            calendar feed parser
  Models.swift         data model, duplicate grouping
  Support.swift        Keychain, HTTP, dates, settings
Support/Info.plist
scripts/build-app.sh
```
