# Xournal Studio for iPad

A pen-first note app for iPad (and a viewer on iPhone) that reads and writes [Xournal++](https://xournalpp.github.io/)
`.xopp` files - the iPad sibling of [Xournal Studio for Windows](https://github.com/robertkleinschuster/xournal-studio-windows),
sharing its C++ core instead of re-implementing it.

- **Lossless .xopp:** the Windows app's document model (an XML tree that keeps everything it read) is compiled for iOS
  unchanged ([docs/core-sharing.md](docs/core-sharing.md)); strokes keep their pressure widths, tools, layers, colors.
- **Apple Pencil first:** every Pencil sample, predicted touches, pressure where the Pencil has it, tiled rendering
  for low latency and bounded memory ([docs/architecture.md](docs/architecture.md)).
- **The app is the file management:** its own library of folders and notes - new, rename in place, duplicate, move,
  delete with undo, favorites, recents, search, thumbnails, import - with the Files app only as a bridge
  ([docs/library.md](docs/library.md)).
- **Everything on the device;** installed and updated through a private development portal
  ([docs/build.md](docs/build.md)).

Native UIKit in Objective-C/Objective-C++, built without Xcode. Status and plans: [docs/roadmap.md](docs/roadmap.md).
German user interface; code, comments and docs in English.

## License

GPL-2.0-or-later, as Xournal++ and the shared core.
