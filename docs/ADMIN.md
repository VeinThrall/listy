# For the admin

Listy is in beta, for invited testers. Testers and the admin sign in separately.

## Signing in as the admin

Open **Listy Admin** with Touch ID or your Mac's password. It locks itself when your screen locks. Keep it on your own Mac.

Press **Open Listy as admin**. You never need an invite: your pass opens every version, works offline, and is signed for your Mac only, so a copy of it is no use anywhere else. After that, **Admin sign-in** on Listy's first screen lets you back in with Touch ID.

## Inviting a tester

1. Type their name and press **Make invite**. The whole message is copied: the download link, the steps and their invite.
2. Paste it to them.

An invite opens one version of Listy. The switch beside a name turns it off; save and publish the update notice for that to take effect.

## Shipping an update

**A push to `main` publishes by itself.** It builds Listy, checks it, and if everything passes makes a public release straight away, with no draft to look over first. A tag that starts with `v` does the same. To change `main` without that, put `[skip ci]` in the commit message.

To look a release over before anyone else sees it, make these changes with `[skip ci]`, then:

1. Raise `ListyRelease` in `Support/Info.plist`, for example to `1.2.0-beta.2`, empty `ListyAlsoOpensWith`, and write what's new in [WHATS-NEW.md](WHATS-NEW.md).
2. Run the **Build Mac app** workflow on GitHub with **draft** on. It builds the .dmg, then installs, opens, tests, updates and removes it on real Macs. Nothing is published unless everything passes.
3. On **Releases**, press the pencil on the new draft, then **Publish release**. The bin beside an older one removes it.
4. Get the new Listy Admin from the run's page: it's in the **Listy** artifact. In it, make new invites and press **Save update notice** with the newest version and the oldest one that may still open. Put the file in `access/status.json` and run **Publish access notice**.

Older versions then show **There's a new Listy** with a download button.

## Your signing key

It's made on your Mac and stays in its Keychain. **Back up…** saves a copy: keep that file somewhere private, because anyone who has it can make invites. Listy only contains the public half (`Support/access-public-key.txt`), which can check an invite but can't make one.

What this protects: nobody can forge an invite without your key, an invite can't pass for the admin's, and old versions can be stopped. What it can't do: make an app on someone else's computer impossible to copy or crack. And while this repository is public, anyone can read the code.

## Building it yourself

You need macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`) or Xcode.

```bash
./scripts/build-app.sh          # build/Listy.app
./scripts/build-admin.sh        # build/Listy Admin.app
./scripts/make-dmg.sh           # build/Listy.dmg
./scripts/make-installer.sh     # build/Install Listy.command, the whole app in one file (only what's in git)
swift test                      # unit tests
```

Look around with sample data and no accounts. Nothing of yours is read or changed, and a **Demo** menu starts each motion on command:

```bash
open -n build/Listy.app --args --demo
```

Run the app's built-in checks: `build/Listy.app/Contents/MacOS/Listy --self-test`

### Signing and notarizing

Without a paid Apple Developer account the app is signed for local use, so macOS asks once before opening it. With one, add the six secrets listed at the top of `.github/workflows/release.yml` and the workflow signs and notarizes the app.

## Checks

Every push to `dev` runs the unit tests and the self-test on GitHub's Macs, opens every screen with sample data, and fails if anything crashes or a moving note is cut off. A release also runs `scripts/verify-mac.sh` on each Mac: it verifies the .dmg and the app inside, installs it, opens it several times, tries every screen, then updates and removes it. The latest results are in [CHECKS.txt](../CHECKS.txt).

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
  SyncEngine, Canvas*, Google*, Gmail,
  Classroom, AppleCalendar, ICS                 reading your accounts
  Kitchen, Tasks, ManualTasks, Stations,
  QuickAdd, Prep, Cook                          tasks, stations, quick add, exam packs, the timer
  Storage, Vault, Migration                     where your data and sign-ins are kept
  Access                                        invites and the admin's sign-in
  Demo, SelfTest                                sample data and the built-in checks
Sources/ListyAccess/     invites, the admin's pass and the signed update notice
Sources/ListyAdmin/      Listy Admin
Widget/                  the widgets
Support/                 icon, property lists, entitlements, sounds
Tests/                   unit tests
```
