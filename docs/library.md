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

## What the library does

| | |
|---|---|
| Browse | a grid of thumbnails (first page, cached on disk by path + size + date), names and dates; folders first; sorted by name (as Finder and File Explorer: "2" before "10") or by date |
| Root | "Alle" (the folder), "Zuletzt" (recently opened), "Favoriten" (pinned) |
| Quick note | "Schnellnotiz": the round button at the bottom corner (and the app icon's quick action) - a new note in the folder shown, opened ready to write (on the iPhone too) |
| New | "Neue Notiz" in the folder shown - named like Xournal++ (`2026-12-05-Notiz-19-30`), never a save dialog, autosaved; "Neuer Ordner", named right away in place |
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
