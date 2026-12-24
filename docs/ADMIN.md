# For the admin

Listy is in beta, for invited testers. There are two separate apps: **Listy**, which everyone uses, and **Listy Admin**, which is only for you. Listy has no admin sign-in and no code that can make an invite, so there is nothing of yours in it to find or break into.

## Opening Listy Admin

Open **Listy Admin** with Touch ID or your Mac's password. It locks itself when your screen locks. Keep it on your own Mac.

The first time, macOS may also ask for your Mac's password to use “Listy Codes signing key”. Press **Always Allow**. After that your key is locked to your Mac itself, and updates don't ask again.

To use Listy yourself, press **Copy my own invite**, open Listy and press **Paste**. You need a new one for each version, like everyone else.

It isn't published anywhere, so you build it on your own Mac: run `./Admin/build.sh`, then drag `build/Listy Admin.app` onto Applications.

## Inviting a tester

1. Press **Copy how to get it** and send that to them. Send **Listy.dmg** with it. They install Listy, click **Copy this Mac's ID** at the bottom of its window, and send you the ID.
2. Type their name, paste the ID and press **Make invite**. The whole message is copied: the steps and their invite. (With a download link under **Options**, the message gives that instead of asking for the file you sent.)
3. Paste it to them.

Send testers **Listy.dmg** only, never **Install Listy.command**: that one has all of Listy's code in it.

The invite opens Listy on that one Mac only, so passing it on is no use, and every invite ends: after 30 days, or on the last day you choose under **Options**, up to a year away. Your own lasts a year. Today reminds a tester in the last five days, so you can send a new one in time. Under **Options** you can also turn off **Works on one Mac only** for someone you'd rather not ask.

An invite opens one version of Listy. The switch beside a name turns it off; press **Save update notice** and upload the file to [listy-notice](https://github.com/VeinThrall/listy-notice) for that to take effect. Listy looks about every six hours. That page is public on purpose, so that every copy of Listy can read it: it holds the version numbers and the ids of stopped invites, never names, invites or code.

## Shipping an update

**A push to `main` publishes by itself.** It builds Listy, checks it, and if everything passes makes a public release straight away, with no draft to look over first. A tag that starts with `v` does the same. To change `main` without that, put `[skip ci]` in the commit message.

To look a release over before anyone else sees it, make these changes with `[skip ci]`, then:

1. Raise `ListyRelease` in `Support/Info.plist`, for example to `1.2.0-beta.2`, empty `ListyAlsoOpensWith`, and write what's new in [WHATS-NEW.md](WHATS-NEW.md).
2. Run the **Build Mac app** workflow on GitHub with **draft** on. It builds the .dmg, then installs, opens, tests, updates and removes it on real Macs. Nothing is published unless everything passes.
3. On **Releases**, press the pencil on the new draft, then **Publish release**. The bin beside an older one removes it.
4. Build the new Listy Admin on your Mac with `./Admin/build.sh`. In it, make new invites and press **Save update notice** with the newest version and the oldest one that may still open. Then upload the file to [listy-notice](https://github.com/VeinThrall/listy-notice): **Add file**, **Upload files**, **Commit changes**. Do this before anyone opens the new Listy, because Listy locks without a notice. A release checks for it with `scripts/check-notice.py`.

Older versions then show **There's a new Listy** with a download button.

## Your signing key

It's made on your Mac and locked to its Secure Enclave, the chip that also guards Touch ID. The file it's kept in only opens on that Mac, after Touch ID or your password. (On a Mac without that chip it stays in the Keychain.)

**Back up…** saves a copy that only opens with a password you choose. Keep it away from your Mac, like on a USB stick. Nobody can recover that password. Until you've made a backup, the older copy in your Keychain stays, so the key can't get lost; after it, that copy goes. Listy only contains the public half (`Support/access-public-key.txt`), which can check an invite but can't make one. Listy Admin tells you if the key on your Mac isn't the one Listy trusts, before you send an invite that wouldn't work.

What this protects: nobody can forge an invite without your key, there's no admin's way into Listy to misuse, and old versions can be stopped. What it can't do: make an app on someone else's computer impossible to copy or crack. And while this repository is public, anyone can read the code.

## Building it yourself

You need macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`) or Xcode.

```bash
./scripts/build-app.sh          # build/Listy.app
./Admin/build.sh                # build/Listy Admin.app
./scripts/make-dmg.sh           # build/Listy.dmg
./scripts/make-installer.sh     # build/Install Listy.command, the whole app in one file (only what's in git)
swift test                      # unit tests
(cd Admin && swift test)        # Listy Admin's, which check that Listy accepts what it signs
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
  Access                                        the lock: pasting an invite
  Demo, SelfTest                                sample data and the built-in checks
Sources/ListyAccess/     reads invites and the update notice, and checks their signatures
Admin/                   Listy Admin, a separate app and package; it also uses ListyAccess
Widget/                  the widgets
Support/                 icon, property lists, entitlements, sounds
Tests/                   unit tests
```
