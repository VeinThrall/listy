# For the admin

Listy is in beta, for invited testers. There are two separate apps: **Listy**, which everyone uses, and **Listy Admin**, which is only for you. Listy has no admin sign-in and no code that can make an invite, so there is nothing of yours in it to find or break into.

Listy Admin's code is in a private repository of its own, [listy-admin](https://github.com/VeinThrall/listy-admin). Its page there says how to open it, invite testers and look after your signing key. This page is about Listy.

## A Listy.dmg for your testers

Run the **Build Mac app** workflow on GitHub and leave **release** off. It builds Listy.dmg for Apple silicon and Intel, then installs, opens, tests, updates and removes it on a real Mac. Nothing is published. When it's done, download **Listy** at the bottom of the run's page: Listy.dmg is in it. Leave the other file, **Install Listy.command**, where it is: it has all of Listy's code in it.

Send **Listy.dmg** to each tester, with their invite from Listy Admin. The disk image has a note with the steps for the first opening.

## Shipping an update

**A tag that starts with `v` publishes by itself.** It builds Listy, checks it, and if everything passes makes a public release straight away, with no draft to look over first. A push to `main` publishes nothing.

To look a release over before anyone else sees it, make these changes, then:

1. Raise `ListyRelease` in `Support/Info.plist`, for example to `1.2.0-beta.2`, empty `ListyAlsoOpensWith`, and write what's new in [WHATS-NEW.md](WHATS-NEW.md).
2. Run the **Build Mac app** workflow on GitHub with **release** and **draft** on. It builds the .dmg, then installs, opens, tests, updates and removes it on real Macs. Nothing is published unless everything passes.
3. On **Releases**, press the pencil on the new draft, then **Publish release**. The bin beside an older one removes it. Once this repository is private, only you can open that page, so download **Listy.dmg** from it and send it to each tester with their new invite.
4. Build the new Listy Admin on your Mac, as [listy-admin](https://github.com/VeinThrall/listy-admin) says. In it, make new invites and press **Save update notice** with the newest version and the oldest one that may still open. Then upload the file to [listy-notice](https://github.com/VeinThrall/listy-notice): **Add file**, **Upload files**, **Commit changes**. Do this before anyone opens the new Listy, because Listy locks without a notice. A release checks for it with `scripts/check-notice.py`.

Older versions then show **There's a new Listy**. They have a download button only when the notice has a link, so leave the link out unless testers can open it.

## Building it yourself

You need macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`) or Xcode.

```bash
./scripts/build-app.sh          # build/Listy.app
./scripts/make-dmg.sh           # build/Listy.dmg
./scripts/make-installer.sh     # build/Install Listy.command, the whole app in one file (only what's in git)
swift test                      # unit tests
./scripts/check-separate.sh build/Listy.app   # nothing of Listy Admin is in Listy
```

Look around with sample data and no accounts. Nothing of yours is read or changed, and a **Demo** menu starts each motion on command:

```bash
open -n build/Listy.app --args --demo
```

Run the app's built-in checks: `build/Listy.app/Contents/MacOS/Listy --self-test`

### Widgets and Siri

macOS only loads those from an app signed in Xcode. Install Xcode, `brew install xcodegen`, run `xcodegen generate` in this folder, open `Listy.xcodeproj`, choose your team for both targets, and press Run.

### Signing and notarizing

Without a paid Apple Developer account the app is signed for local use, so macOS asks once before opening it. With one, add the six secrets listed at the top of `.github/workflows/release.yml` and the workflow signs and notarizes the app.

## Checks

The **UI preview** workflow, started by hand, runs the unit tests and the self-test on GitHub's Macs, opens every screen with sample data, and fails if anything crashes or a moving note is cut off. With `robot` filled in, a script (`scripts/robot`) clicks, types and drags its way through everything in Listy instead, with one line of results for each thing. A release also runs `scripts/verify-mac.sh` on each Mac: it verifies the .dmg and the app inside, installs it, opens it several times, tries every screen, then updates and removes it. The results are on the run's own page, under Actions.

## What's where

```
Sources/Listy/
  App, RootView, Menus, MenuBar, Background     the app, its windows, menus and menu bar ticket
  TodayView, Rail, TasksViews, CalendarViews,
  PrepView, NotesView, Reports, ConnectionsView the pages
  Desk, DeskNotes, RailStretch, StickyNotes     what's on the desktop
  Printer, Receipt                              the receipt printer
  Paper, Carry, Tape, Crumple, Burn, Flight     how paper looks and moves
  Steel, Spike, Lighter                         the rail, the spike and the lighter
  SyncEngine, SyncSupport, AppleCalendar        reading your Mac's calendars
  Kitchen, Tasks, ManualTasks, Stations,
  QuickAdd, Prep, Cook                          tasks, stations, quick add, exam packs, the timer
  Storage, Vault                                where your data is kept, and clearing old sign-ins
  Access                                        the lock: pasting an invite
  Demo, SelfTest                                sample data and the built-in checks
Sources/ListyAccess/     reads invites and the update notice, and checks their signatures (listy-admin uses it too)
Widget/                  the widgets
Support/                 icon, property lists, entitlements, sounds
Tests/                   unit tests
```
