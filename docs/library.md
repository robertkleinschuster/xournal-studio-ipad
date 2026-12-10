# The library: the app is the file management

The library is not a wrapper around the system's document browser. It is the app's own file management, working
directly on a plain folder tree in the app's container - fast, and the same everywhere in the app.

## Storage

- The library is the app's **Documents** folder: folders, `.xopp` notes and their PDFs next to them - the same layout
  as the Windows app's project folder, so a notebook repository looks identical on both (and git sync, the next
  milestone, needs no conversion).
- A note refers to its PDF by name, relative to the note (upstream's `domain="absolute"` with a relative path), exactly
  as the Windows app writes it.
- **The Files app is only a bridge:** `UIFileSharingEnabled` makes the folder visible there ("Auf meinem iPad" ->
  "Xournal Studio") for backup and export. Changes made there reach the library through an `NSFilePresenter`
  (`XSFolderWatcher`) - no polling. The app's own file operations are coordinated (`NSFileCoordinator`).

## Opened folders (any folder as a project folder)

"+" -> **Ordner öffnen …** opens any folder the Files app reaches - iCloud Drive, "Auf meinem iPad", an external
drive, another app's folder (a git client's working copy) - as a project folder, where it is: nothing is copied. The
library keeps a security-scoped bookmark (`XSLibrary addLocation:`; stale bookmarks are renewed at launch, one that does
not resolve - a drive not connected - is kept and shown again when it is back) and shows the folder in its root like a
folder of its own (drive symbol, "Geöffneter Ordner"). Inside it everything works as in the library: notes, PDFs,
folders, search (names and contents), the tasks of its todo.txt (and its reminders), "Seiten aus PDF oder Notiz", and
git sync when it is a repository. Its changes by other apps reach the library like the library's own (an
`NSFilePresenter` per folder). Notes are read coordinated (`NSFileCoordinator`), so a file a provider keeps in the
cloud only is brought to the device before it opens.

An open note watches its own file too (`XSDocument watchFile`, an `NSFilePresenter`; the app's own saves are
coordinated with it and never count): when another app or device writes it while it is open, an unchanged note is
loaded again ("Anderswo geändert – neu geladen"), and one with unsaved writing asks as a git pull does - **Meine als
Kopie speichern**, **Neu laden (meine verwerfen)**, **Meine behalten** - with saves held until the answer, so the
autosave never silently replaces the other version (review 2026-12-10). A note moved by another app follows its new
place.

## Error log

As the Windows app's `errors.log`: the app keeps its log on the device (`app/App/XSDiagnostics`) - the core's and the
app's lines in `Library/Logs/xournal.log`, every error also in `Library/Logs/errors.log` (each kept as the last two of
2 MB), an Objective-C exception that ends the app with its call stack, and the crash and hang reports iOS hands over on
a later launch (MetricKit) as JSON in `Library/Logs/Diagnosen`. Nothing leaves the device by itself: **Fehlerprotokoll
teilen …** (the library's Sortieren menu) shares the files where the user chooses ([privacy.md](privacy.md)).

The opened folder itself is never renamed, moved, duplicated or deleted from the app: its menu has only **Aus der
Bibliothek entfernen** (the bookmark is forgotten, the folder and its files stay) and, in a repository, the sync's
actions. Settings that name files in it (recents, favorites, the last task list) keep their absolute paths; the
library's own keep paths relative to it (its container moves with app updates).

## Windows (iPad)

The iPad shows as many windows of the app as the user opens: a note's menu **In neuem Fenster öffnen**, or a note
dragged from the grid to the screen's edge - Split View puts the exercise next to the notes. Each window is a library
with the note on top; after a relaunch each window comes back with its note at its page (`NSUserActivity`
`tools.robs.xournalstudio.note`, the scene's restoration activity). A note is open in one window at a time (its
autosave and undo are one): opening it again brings its window forward. A tapped reminder opens its list in the window
in front.

A note opens at the page it was left at (kept per note, following renames and moves; a search hit or a task's link
opens its own page).

## What the library does

| | |
|---|---|
| Browse | a grid of thumbnails (first page, cached on disk by path + size + date), names and dates; folders first; sorted by name (as Finder and File Explorer: "2" before "10") or by date |
| Root | "Alle" (the folder), "Zuletzt" (recently opened), "Favoriten" (pinned) |
| Quick note | "Schnellnotiz": the round button at the bottom corner (and the app icon's quick action) - a new note in the folder shown, opened ready to write (on the iPhone too) |
| New | "Neue Notiz" in the folder shown - named like Xournal++ (`2026-12-05-Notiz-19-30`), never a save dialog, autosaved; "Neuer Ordner", named right away in place (a tap while naming takes the name first; a folder shown follows when it is renamed or moved, and one that is gone elsewhere goes back to the nearest folder still there) |
| Rename | in place, in the cell (the name field replaces the label) |
| Duplicate | "Name - Kopie" next to it |
| Move | "Verschieben nach…" (the app's own folder list), or drag and drop onto a folder |
| Select several | "Auswählen": move or delete them together |
| Discard | in a synchronised folder: "Änderungen verwerfen …" - back to the last sync, the current versions into the trash ([git-sync.md](git-sync.md)) |
| Delete | into the app's own trash (outside the library, never synced), with "Widerrufen" |
| Search | the whole library: names (title) and contents - typed texts, PDF text, handwriting, text in pictures - case and accents ignored; a content hit opens the note at its page ([documents.md](documents.md)) |
| Import | the share sheet ("In Xournal Studio öffnen") and other apps' files: the app asks for the target folder in its own picker and copies the file there; drag and drop from other apps into a folder; "+" -> "PDF oder Notiz importieren…" into the folder shown |
| Pictures | "+" -> "Bild als neue Notiz" (Fotos, Dateien, Zwischenablage), or pictures dropped from another app: a note of the picture |
| Export | a note's menu -> "Teilen und exportieren …" (PDF or .xopp; share sheet, Files, a library folder) |
| PDF | opening a PDF makes a new note for it, named after it, next to it (as the Windows app opens a PDF as a new document) |

Rules, as on Windows: everything is shown as it is (only hidden files - a leading dot - are not); nothing is renamed,
moved or deleted along with something else (moving a note does not move its PDF); names are never chosen behind the
user's back except for a brand-new note, which can be renamed any time.

The same library on the iPhone (size classes): the grid has as many columns as fit.
