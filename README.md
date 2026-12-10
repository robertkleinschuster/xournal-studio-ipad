# Xournal Studio for iPad

A pen-first note app for iPad (and a viewer on iPhone) that reads and writes [Xournal++](https://xournalpp.github.io/)
`.xopp` files - the iPad sibling of [Xournal Studio for Windows](https://github.com/robertkleinschuster/xournal-studio-windows),
built on a C++ core that started as the Windows app's and is now this app's own.

- **Lossless .xopp:** a document model that keeps everything it read (an XML tree), tested with a byte-exact round
  trip ([docs/core-origin.md](docs/core-origin.md)); strokes keep their pressure widths, tools, layers, colors.
- **Apple Pencil first:** every Pencil sample, predicted touches, pressure where the Pencil has it, tiled rendering
  for low latency and bounded memory ([docs/architecture.md](docs/architecture.md)); pen, a pencil that shades with
  tilt, highlighter, exact eraser, lasso (move, scale, copy, paste), shapes - also drawn freehand and recognized, in
  one stroke or several, as Xournal++'s recognizer does -, texts - all written as Xournal++ writes them; palm rejection, finger drawing on demand,
  two-finger undo ([docs/editor.md](docs/editor.md)).
- **iPhone too:** the viewer, light editing with a finger and quick notes.
- **The app is the file management:** its own library of folders and notes - new, rename in place, duplicate, move,
  delete with undo, favorites, recents, search, thumbnails, import - with the Files app only as a bridge
  ([docs/library.md](docs/library.md)).
- **Never leave the app:** page navigator, full screen, vector PDF export and the share sheet, pictures from Photos,
  Files and the clipboard, full-text search across the library - typed text, PDF text, handwriting and text in
  pictures recognised on the device ([docs/documents.md](docs/documents.md)).
- **Lecture PDFs:** the outline, links, selecting and copying text, scanned pages found by the search, pages of another
  PDF or note inserted, paper scanned with the camera ([docs/pdf.md](docs/pdf.md)).
- **Tasks (todo.txt) as on Windows:** the repository's `todo.txt` as a list - grouped by course (project), context,
  priority or due date, ticked off with one tap, a task linked to the page in sight and opened there again; the same
  file and rules as the Windows app's Aufgaben pane, synced with the notes, with reminders for what is due ([docs/tasks.md](docs/tasks.md)).
- **Git sync with the Windows app:** a library folder can be a git repository (e.g. on GitHub); it syncs on its own -
  same commits, same rebase, same conflict handling, the same "Änderungen verwerfen" as Xournal Studio for Windows, also
  in the background ([docs/git-sync.md](docs/git-sync.md)).
- **Everything on the device;** installed and updated through a private development portal
  ([docs/build.md](docs/build.md)).

Native UIKit in Objective-C/Objective-C++, built without Xcode. Status and plans: [docs/roadmap.md](docs/roadmap.md).
German user interface; code, comments and docs in English.

## License

GPL-2.0-or-later (`LICENSE`), as Xournal++.
