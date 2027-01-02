# Security

Listy runs on your Mac and has no server. This page says what it protects, from whom, and what it can't do.

## What's worth protecting

- Your tasks, notes, receipts and reports
- What's in your Mac's calendars, if you let Listy read them
- The admin's signing key, which makes testers' invites

## Who does what

| | Can | Can't |
|---|---|---|
| Someone without an invite | Open the sign-in screen | See or do anything else |
| A tester | Use the version their invite is for | Make invites, or use a stopped version. There's no admin sign-in to try |
| The admin | Make and stop invites, in Listy Admin on their own Mac | See testers' tasks: nothing is sent anywhere |

## How it's protected

- **No accounts.** Listy connects to no school, Google or email account, so it holds no password, sign-in or private link to one. What earlier versions kept in the macOS Keychain for AnimoSpace and Google is deleted, unread, when the new version opens. If macOS won't let one go, **Delete all my data** says so. (Google still lists Listy until you remove it at myaccount.google.com/permissions.)
- **Files** are in a folder only your user can open. What was read from your calendars stays on this Mac, also when your own tasks and notes are in iCloud Drive, and the notes on its events aren't written to a file at all.
- **Reading, not changing.** Calendar changes are off until you turn them on, and deleting asks first.
- **Text from outside is data.** Calendar entries are searched for a course, what's covered and recordings, and shown. They are never run, never opened by themselves, and never treated as instructions.
- **Addresses** are checked before anything is fetched or opened: `https` only.
- **Invites and update notices** are signed (Curve25519). The app only holds the public half of the key. An invite opens one version, on one Mac unless the admin chooses otherwise, and always runs out. Setting the Mac's clock back alone doesn't make it last: Listy remembers the latest time it has seen, and checks the real time online when it can. The lock keeps honest people honest. It's not a wall: someone determined can get past it on their own Mac. A Mac's ID is a one-way hash: it doesn't say anything about the Mac.
- **The signing key** is locked to the admin's Mac's Secure Enclave and opens only after Touch ID or the Mac's password. Its backup is encrypted (AES-GCM) with a password, worked through 600,000 times (PBKDF2) to make guessing slow.
- **While your Mac is locked,** Siri and the buttons on a reminder ask you to unlock it before they read or change a task.
- **Stopping an invite** goes through a small public page, [listy-notice](https://github.com/VeinThrall/listy-notice). It holds version numbers and the ids of stopped invites, and nobody can change what it says without the signing key. It lasts: each new notice also stops everyone the last one did, even if the admin's list gets lost. Listy looks at that page each time it opens and every six hours, and locks after three days without it. Listy Admin locks itself after five minutes in other apps.
- **Other programs** can't load code into Listy or Listy Admin or read their memory while they run: both use macOS's hardened runtime.
- **Listy Admin is another app.** Its code is in a private repository of its own, it's built on the admin's Mac, and it's never published. Every build of Listy is checked for anything of it, down to the words inside the program.
- **No third-party code.** Listy uses only what comes with macOS, so there are no packages to trust.
- **The repository** holds code only. `.gitignore` blocks data files, and a check fails the build if one is added.

## What it can't do

- Stop someone who already controls your Mac account from reading what you can read.
- Make the app impossible to copy or crack on someone else's Mac, or stop anyone reading this public code.
- Take back what's already on a stopped tester's Mac, like Listy itself or their own tasks. Stopping an invite locks Listy; it doesn't delete anything. Someone who changes the program itself can get around the lock on their own Mac, but not make an invite for anyone else.

## Found a problem?

Please report it privately with GitHub's **Report a vulnerability** button (Security tab) or to the person who invited you. Don't put invites or private data in an issue.
