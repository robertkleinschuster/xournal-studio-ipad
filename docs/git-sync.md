# Git sync

A library folder can be a **workspace**: a git repository with a remote (GitHub over HTTPS, or any git server with
smart HTTP). The app keeps it in sync on its own, entirely on the device - no Mac, no git installation, no other app.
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
| When it is committed | when the user syncs (button, menu) | whenever a sync runs (see "When") - the commit step itself is the same |
| Pull strategy | fetch, then fast-forward when there is nothing local, else **rebase** the local commits onto the upstream branch; never a merge commit | the same (`GitSync::Sync`, `rebase::OntoUpstream`, `branch::FastForward`) |
| Push | HEAD's branch to its upstream branch; a refusal because the server moved: fetch, rebase, push again, up to 4 attempts | the same loop |
| Conflict | the rebase is aborted (`git_rebase_abort`), the local commit stays, nothing is pushed; `SyncConflict` "Konflikt in a, b"; never left mid-rebase | the same; plus the app offers the resolution (below) |
| Pull only | fast-forward, or rebase with a clean working tree; never commits | `GitSync::Pull`, the same (not used by the app's triggers) |
| Status | `GetStatus` / `WithFolders`, ahead/behind from the local references, the sync button's texts (`SyncStatus`) | the same functions and texts (`SyncState.h`), plus a per-item state (below) |
| Sign-in | the Credential Manager's `git:https://host` (Git for Windows' entries), user name + password/token | the Keychain, generic password with service `git:https://host` - the same target names (`GitCredentials::Targets`) |
| LFS | not supported (libgit2 has no LFS) | not supported, for the same reason: pointer files stay pointer files on both |
| `.gitattributes` | none written; the repository's own are honoured by libgit2 | none written; honoured the same way. `.xopp` (gzip) and PDF contain NUL bytes, so git treats them as binary without attributes - no line-ending conversion on either side |
| Line endings, names | `core.autocrlf` as the user's git sets it | no autocrlf (libgit2's default); notes are binary anyway. libgit2 is built with iconv, so `core.precomposeunicode` works for names with umlauts |

Not ported: `Discard` ("Änderungen verwerfen" of the Windows explorer) and the background fetch timer (`RemoteFetch`):
the iPad syncs on its triggers instead of fetching every five minutes.

## Setting up (iPad additions)

The Windows app opens a folder git already manages. On the iPad there is no git, so the app sets the repository up
(`Workspace::Connect`), always ending in the layout the Windows app expects - one branch tracking `origin`'s:

- **"Aus Git klonen …"** (sync button menu): a new folder in the folder shown, named after the repository, gets a clone.
  An empty remote gets a first, empty commit on `main`, pushed. A server whose `HEAD` names a branch it does not have
  (a bare repository made before `main` was git's default) gives its only branch; with several the setup is refused.
- **"Mit Git verbinden …"** (a folder's context menu, or the sync menu for the folder shown): a folder with notes is
  committed and pushed as `main` - only to a remote **without** branches. A remote that already has notes is refused
  with the hint to clone it instead: two unrelated histories are never merged.
- Refused inside another workspace or around one (no nested repositories). A failure leaves the folder as it was.
- The form asks for the address, user name and token (GitHub: a fine-grained personal access token with
  "Contents: Read and write" for the repository), and name and e-mail for the commits (remembered). The token goes
  into the Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`: readable by the background push, not in
  backups); "Anmeldung ändern …" in a workspace's details replaces it.

## When

| Trigger | What |
|---|---|
| App launch, coming to the foreground | every workspace syncs |
| A note is closed (after its save) | its workspace syncs |
| The app goes to the background | every workspace syncs inside `beginBackgroundTask` - the final push |
| "Jetzt synchronisieren" | that workspace, at once (also right after a failure) |
| Offline or another error | again after 30 s, doubling up to every 15 min while the app is in front, and at once when `NWPathMonitor` says the network is back |
| Refused sign-in | waits for new credentials ("Anmeldung ändern …"); the library says so once, with an "Anmelden" action |
| Conflict | waits for the user's answer; the library says so once, with a "Lösen" action |

A sync asked for while one runs for the same workspace runs once more right after it. `BGTaskScheduler` (syncing
while the app is not running) needs an entitlement and an `Info.plist` registration that development builds of this
app do not have yet; the background task covers the push when leaving the app.

**Open notes.** Before a sync the open note of that workspace is saved, and its saves wait while the sync runs (the
Windows app's `DeferSave`). If the pull changed the note: nothing written meanwhile - it is opened again from the file
("Auf einem anderen Gerät geändert – neu geladen."); written meanwhile - the Windows app's question
(`ResolvePulledDocument`): "Meine als Kopie speichern" (default), "Neu laden (meine verwerfen)", "Meine behalten"
(the pulled version stays in the history).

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

The result is pushed like any sync - the Windows app sees an ordinary linear history with the copy as a new file.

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
setting up (clone, connect, empty remote, a server whose `HEAD` names no branch, refusals), commit and push with the
Windows message, pending states (uncommitted, unpushed, incoming after a fetch), fast-forward pull, rebase without merge
commits, pull only, deletions, offline (a refused connection), conflicts (aborted, shown only where they are, the three
resolutions, deletion against change), credential target names, the status texts.

## On the device (what was checked, 2026-12-06)

On the test iPhone (viewer, iOS 27): "Aus Git klonen …" of a public GitHub repository over HTTPS without a token
(SecureTransport, system trust), badges "synchronisiert"; a new note is "ausstehend", closing it commits and tries
to push, and the refused upload without credentials says "Keine Git-Anmeldung für github.com gespeichert …".
A push to a real repository needs a token and a test repository of the user's.
