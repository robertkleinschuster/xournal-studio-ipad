# Git sync

A library folder can be a **workspace**: a git repository with a remote (GitHub over HTTPS, or any git server with
smart HTTP). The user runs git by hand (Commit, Pull, Push, Fetch, Synchronisieren) or lets the app sync on its own
("Automatisch synchronisieren", per workspace and device) - entirely on the device - no Mac, no git installation, no other app.
The same repository can be the project folder of [Xournal Studio for Windows](https://github.com/robertkleinschuster/xournal-studio-windows):
both apps commit, pull and push it the same way, so a notebook moves between Windows and the iPad without anything to
convert or configure.

## Layers

```
app/Sync/XSSyncCenter      when to sync (triggers, retry, network), the open notes held during a sync
app/Sync/XSGitBridge       the core's git calls for Objective-C; errors as plain German NSError
app/Sync/XSSync*Controller the setup form (clone / connect) and a workspace's details (status, conflicts, sign-in)
app/Library/…+Sync         the sync button, the folders' sync actions, the badges in the grid
app/Editor/…+Sync          a note the sync changed while it was open
core/git                   the sync on libgit2 (GitSync, Workspace, Conflicts, SyncState, GitCredentials)
```

Every git call runs on one serial background queue; the editor never waits for the network.

## The same semantics as the Windows app

The core's `core/git` is a port of the Windows app's `services/git` (taken at commit `1594e0ab`, read only), with
iPad additions for what the Windows app leaves to git itself (setting a workspace up, resolving a conflict). What
decides whether two clients get along is identical:

| | Xournal Studio for Windows (`services/git`) | Xournal Studio for iPad (`core/git`) |
|---|---|---|
| Library | libgit2 1.9.7 (vcpkg), HTTPS through WinHTTP | libgit2 1.9.7 (pinned, checksummed, `tools/libgit2`), HTTPS through Apple's Security framework (SecureTransport) |
| What is committed | everything in the working directory: `git_index_add_all("*")` + `git_index_update_all` (new, changed, deleted; `.gitignore` respected) | the same calls (`branch::CommitAll`) |
| Commit message | `Sync from <computer name> (yyyy-MM-dd HH:mm)` + LF, local time | the same format; the name is the device's (`UIDevice.name`, e.g. "iPad") |
| Author, committer | `user.name` / `user.email` from git's config; missing ones: "Git-Name und -E-Mail sind nicht eingestellt" | the same lookup; the setup form writes them into the workspace's `.git/config` |
| When it is committed | when the user syncs (button, menu) | when the user commits or syncs; with "Automatisch synchronisieren" also on the triggers (see "When") - the commit step itself is the same |
| Pull strategy | fetch, then fast-forward when there is nothing local, else **rebase** the local commits onto the upstream branch; never a merge commit | the same (`GitSync::Sync`, `rebase::OntoUpstream`, `branch::FastForward`) |
| Push | HEAD's branch to its upstream branch; a refusal because the server moved: fetch, rebase, push again, up to 4 attempts | the same loop |
| Conflict | the rebase is aborted (`git_rebase_abort`), the local commit stays, nothing is pushed; `SyncConflict` "Konflikt in a, b"; never left mid-rebase | the same; plus the app offers the resolution (below) |
| Pull only | fast-forward, or rebase with a clean working tree; never commits | `GitSync::Pull`, the same ("Pull") |
| Commit only, push only | git's own commands | `GitSync::Commit` (the user's message; empty: the sync's), `GitSync::Push` (fetches first; refused when the server has commits this device has not - never rebases) |
| Status | `GetStatus` / `WithFolders`, ahead/behind from the local references, the sync button's texts (`SyncStatus`) | the same functions and texts (`SyncState.h`), plus a per-item state (below) |
| Sign-in | the Credential Manager's `git:https://host` (Git for Windows' entries), user name + password/token | the Keychain, generic password; stored per repository (`git:https://host/owner/repo`, git's name with `credential.useHttpPath`) so each workspace keeps its own fine-grained token, and looked up there first, then under the Windows names (`git:https://user@host`, `git:https://host`; `GitCredentials::Targets`, tested) |
| LFS | not supported (libgit2 has no LFS) | not supported, for the same reason: pointer files stay pointer files on both |
| `.gitattributes` | none written; the repository's own are honoured by libgit2 | none written; honoured the same way. `.xopp` (gzip) and PDF contain NUL bytes, so git treats them as binary without attributes - no line-ending conversion on either side |
| Line endings, names | `core.autocrlf` as the user's git sets it | no autocrlf (libgit2's default); notes are binary anyway. libgit2 is built with iconv, so `core.precomposeunicode` works for names with umlauts |

Not ported: the background fetch timer (`RemoteFetch`): the iPad syncs on its triggers (and in the background through
`BGTaskScheduler`) instead of fetching every five minutes. `Discard` is ported: see "Änderungen verwerfen".

## Setting up (iPad additions)

The Windows app opens a folder git already manages. On the iPad there is no git, so the app sets the repository up
(`Workspace::Connect`), always ending in the layout the Windows app expects - one branch tracking `origin`'s:

- **"Aus Git klonen …"** (sync button menu): a new folder in the folder shown, named after the repository, gets a clone.
  An empty remote gets a first, empty commit on `main`, pushed. A server whose `HEAD` names a branch it does not have
  (a bare repository made before `main` was git's default) gives its only branch; with several the setup is refused.
- **"Mit Git verbinden …"** (a folder's context menu, or the sync menu for the folder shown): a folder with notes is
  committed and pushed as `main` - only to a remote **without** branches. A remote that already has notes is refused
  with the hint to clone it instead: two unrelated histories are never merged.
- Refused inside another workspace or around one (no nested repositories). A failure leaves the folder as it was;
  once the first push is through nothing talks to the server any more (the remote-tracking branch is written from what
  was pushed), so no failure can leave a commit on the server that a retry would find "not empty".
- The form asks for the address, user name and token (GitHub: a fine-grained personal access token with
  "Contents: Read and write" for the repository), and name and e-mail for the commits (remembered). The token goes
  into the Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`: readable by the background push, not in
  backups); "Anmeldung ändern …" in a workspace's details replaces it - that workspace's only (review 2026-12-10: one
  token per host was overwritten by the next workspace's sign-in). After a changed sign-in a manual workspace is only
  fetched (the new token is tried, nothing committed).

## Manual or automatic (user, 2026-12-10)

"Es soll nicht automatisch committed werden oder zumindest ein Toggle geben; manuelles Committen, Pushen, Pullen soll
möglich sein." Per workspace and device the switch **"Automatisch synchronisieren"** (the sync menu, a folder's "Git"
menu, the details sheet) - **off unless turned on**, also for workspaces set up before. It is kept in the workspace's
own `.git/config` (`xournalstudio.autosync`, `Workspace::GetAutoSync`/`SetAutoSync`, tested): local to the device,
never committed or pushed, and it moves with the folder.

- **Off (manual):** nothing is committed or uploaded without the user. At launch and in front the workspace is only
  fetched (the status shows "↓2"; a failed fetch is logged, not shown). No retries, no background runs, closing a note
  only refreshes the badges. Whatever else would start a sync there - a retry or 5 s timer planned before the switch
  was turned off, a run joined behind another, a changed sign-in - is a fetch (`XSSyncCenter run:` without work); a
  conflict is resolved by pulling (`Conflicts::ResolveByPulling`: nothing committed, nothing pushed; tested).
- **On:** the triggers below, as before.

The steps, the same in the menus and the sheet (`XSSyncSheetViewController gitActionsFor:` / `perform:on:from:`,
`XSSyncCenter perform:on:message:completion:`): **Synchronisieren** (commit, pull, push), **Commit …** (asks for the
message; the placeholder is the sync's "Sync from iPad (…)"), **Pull**, **Push**, **Fetch**. Sync, commit and pull hold
the open notes as a sync does (saved before, a note a pull changed goes to its editor); fetch and push touch no file and
hold nothing, so writing goes on. A step is refused while another step of the workspace runs - a manual step is never
queued behind another. A pull over a note changed here that the server changed too is refused naming the note ("Holen
geht nicht: … wurde hier geändert und auf dem Server auch"); a workspace on no branch (detached HEAD) or without a
commit says so, and a commit there is refused (it would be lost); a fetch without an upstream branch says there is
nothing to fetch. While git works in a workspace, the library refuses renaming, moving, deleting or removing a folder in
or around it (a toast: "… wird gerade synchronisiert"): libgit2 would write on into the old path.

Every step starts by repairing what an interrupted one left: a rebase the app was stopped in (HEAD detached, the
server's files in the working tree) is aborted first, so the branch and the user's files are as before
(`rebase::RecoverInterrupted`, tested). No transfer hangs: libgit2 gives up after 15 s without a connection and 60 s
without a byte (`GIT_OPT_SET_SERVER_CONNECT_TIMEOUT` / `_SERVER_TIMEOUT`), so notes held by a step are never held
by a dead network.

## When (automatic)

| Trigger | What |
|---|---|
| App launch, coming to the foreground | every workspace syncs |
| A note is closed (after its save) | its workspace syncs |
| The app goes to the background | every workspace syncs inside `beginBackgroundTask` - the final push |
| "Jetzt synchronisieren" | that workspace, at once (also right after a failure) |
| Offline or another error | again after 30 s, doubling up to every 15 min while the app is in front, and at once when `NWPathMonitor` says the network is back |
| Refused sign-in | waits for new credentials ("Anmeldung ändern …"); the library says so once, with an "Anmelden" action |
| Conflict | waits for the user's answer; the library says so once, with a "Lösen" action |

A sync asked for while one runs for the same workspace runs once more right after it.

**In the background** (`XSBackgroundSync`): an app refresh task and a processing task that needs the network
(`BGTaskScheduler`; identifiers `tools.robs.xournalstudio.sync` and `…sync-processing` in `Info.plist`'s
`BGTaskSchedulerPermittedIdentifiers`, `UIBackgroundModes` `fetch` and `processing`). Neither needs an entitlement - the
development profile carries none for them and none is asked for; background modes are `Info.plist` keys. Both are
registered at launch and asked for again (earliest in 15 minutes) whenever the app goes to the background with
workspaces; iOS decides when they run. A run finds the workspaces again and syncs only what may sync without the user:
never while an open note has unsaved edits, never offline, never before a workspace's retry delay after a failure is
over (the same 30 s ... 15 min backoff), never a workspace waiting for a sign-in or a conflict answer. Launched by iOS for
such a task, the app does not also run its launch sync.

**Open notes.** Before a sync the open note of that workspace is saved, and its saves wait while the sync runs (the
Windows app's `DeferSave`). If the pull changed the note: nothing written meanwhile - it is opened again from the file
("Auf einem anderen Gerät geändert – neu geladen."); written meanwhile - the Windows app's question
(`ResolvePulledDocument`): "Meine als Kopie speichern" (default), "Neu laden (meine verwerfen)", "Meine behalten"
(the pulled version stays in the history).

## Änderungen verwerfen

The Windows explorer's "Änderungen verwerfen", the same semantics (`GitSync::PlanDiscard` / `Discard`, ported from the
Windows app's `services/git/src/Discard.cpp` with its tests, on the iPad's case-sensitive names): for a file, a folder
with everything in it, or a whole workspace, every change since the last commit goes - files of the last commit get its
content back (deleted ones come back), files that are new since go to the app's trash, a rename (in the index) restores
the old name and removes the new one, files only in the index are taken out of it. The current versions of the files
that are overwritten are kept as copies in the trash first, so "Widerrufen" brings them back (the copies are put back
over the restored files, the new files back in place; a deleted file that came back stays).

"The last commit" is the last Commit or sync (with "Automatisch synchronisieren" every trigger commits, so it is
typically the note being written) - the texts say "seit dem letzten Commit".

- **In the editor:** "Mehr" -> "Änderungen verwerfen …" (only in a synchronised folder). The note is saved and held
  while the question is open; after "Verwerfen" it is opened again from the restored file (a note that was new is gone
  and the editor closes).
- **In the library:** a pending item's context menu (note or folder) and a workspace's sync menu ("Alle Änderungen
  verwerfen …"). A note open in the editor is not discarded from the library.
- The question lists what happens, as the Windows dialog does: "Bekommen den Stand des letzten Commits zurück:
  …", "Die jetzige Fassung kommt in den Papierkorb.", "Neu seit dem letzten Commit – kommen in den Papierkorb:
  …" (at most eight names per list, "… und n weitere").
- It runs as one step on the git queue, between syncs: the plan is made again there and must equal the one the user
  confirmed - if a sync committed in between, nothing happens ("Der Ordner hat sich inzwischen geändert"). Copies and
  trash first, git last; if git fails, the files are put back. Nothing is lost on any path.

## Status in the library

`ReadState` reads a workspace without the network (the server's side as of the last fetch) and gives every file or
folder one of three states, shown as a badge on its card and in its accessibility label:

| State | Badge | Meaning |
|---|---|---|
| synchronisiert | ☁︎✓ grey | nothing to commit, to send or to fetch |
| ausstehend | ☁︎↻ orange | changed here (uncommitted, or committed and not yet pushed), or changed on the server and not yet here; a workspace without upstream branch |
| Konflikt | ☁︎! red | a sync would conflict on it: the rebase done **in memory** (`Conflicts::Find`), nothing changes on disk |

A folder has the strongest state of what is in it. The sync button in the bar shows the state of the workspace
shown (or of all below the folder), its menu the Windows app's texts ("3  ↑1  ↓2") and the actions; "Details …"
opens the workspace's sheet: state in words, the last error, last sync, server, "Anmeldung ändern …".

## Conflicts

As on Windows the conflicting sync is aborted and the local commit kept. The Windows app then sends the user to git;
the iPad offers its three answers to a note changed on two devices, for all conflicting files of the workspace
(`Conflicts::Resolve`, a sync whose rebase answers each conflict):

| Answer | Result |
|---|---|
| Beide behalten (meine als Kopie) | the other device's version at the path, mine as "Name (Kopie von iPad).xopp" next to it |
| Meine behalten | mine at the path; the other version stays in the history |
| Version vom anderen Gerät übernehmen | the other version; mine stays in the history |

The result is pushed like any sync - the Windows app sees an ordinary linear history with the copy as a new file. In a
workspace synced by hand the answer is a pull (`Conflicts::ResolveByPulling`): the user's other changes stay
uncommitted and nothing is uploaded until they push.

## What is not synced

Only the library's files are a workspace's content. What the app keeps for itself lives outside it, in the app's
Caches and Application Support: thumbnails, the full-text search index (`Caches/SearchIndex.bin`), exports
(`Caches/Export`, removed at the next export and at launch) and the trash. An export enters the workspace only when
the user saves it into a library folder ("In der Bibliothek sichern …"); a picture put on a page is part of the note
(an `<image>` element), so it syncs with the note and adds no file ([documents.md](documents.md)).

## Errors

Plain German, from the failure's kind (`SyncError::Kind`, never guessed from a text): no connection ("Keine Verbindung
zum Server …" - libgit2's network errors, and in a transfer step its "failed to connect" OS errors), refused sign-in,
conflict, and the core's own German messages (setup refusals); anything else says that it will be retried and leaves
libgit2's message in the log.

## libgit2

`tools/libgit2 ios|mac` builds libgit2 **1.9.7** - the latest release and the Windows app's version - from its
release tarball (SHA-256 `1a4fbe75…75e7`, fetched once into `build/deps`) with upstream's CMake, static:

- `USE_HTTPS=SecureTransport`: Apple's TLS and the system trust store, no OpenSSL. SecureTransport is deprecated but
  still in the iOS 27 SDK and libgit2's only Apple-native backend (there is no Network.framework stream); the switch
  is one option once libgit2 has one.
- `USE_SHA1=CollisionDetection` (SecureTransport would pick CommonCrypto; git and the Windows app use collision
  detection), `USE_SHA256=CommonCrypto`, `USE_SSH=OFF`, no GSSAPI/NTLM, bundled llhttp and PCRE (the same regex
  everywhere), the SDK's zlib and iconv, `ENABLE_REPRODUCIBLE_BUILDS` (deterministic archives through `llvm-ar`).
- iOS: clang-22 `--no-default-config -target arm64-apple-ios26.0` with the iOS SDK, the app's deployment target.
  Mac (tests): the same options against the system's zlib and iconv.
- Licence: GPL-2.0 with the linking exception (its bundled xdiff LGPL-2.1+, SHA-1 collision detection MIT, llhttp
  MIT, PCRE BSD-3-Clause), all compatible with this app's GPL-2.0-or-later.

## Tests

`tools/core-test` runs the git tests against local bare repositories (file:// remotes), two "devices" per test:
"Änderungen verwerfen" (a file, a folder and nothing beside it, the whole workspace, deleted files, staged files,
renames; case-sensitive names), setting up (clone, connect, empty remote, a server whose `HEAD` names no branch, refusals), commit and push with the
Windows message, pending states (uncommitted, unpushed, incoming after a fetch), fast-forward pull, rebase without merge
commits, pull only, deletions, offline (a refused connection), conflicts (aborted, shown only where they are, the three
resolutions, deletion against change), credential target names, the status texts.

## On the device (what was checked, 2026-12-06)

On the test iPhone (viewer, iOS 27): "Aus Git klonen …" of a public GitHub repository over HTTPS without a token
(SecureTransport, system trust), badges "synchronisiert"; a new note is "ausstehend", closing it commits and tries
to push, and the refused upload without credentials says "Keine Git-Anmeldung für github.com gespeichert …".
A push to a real repository needs a token and a test repository of the user's.
