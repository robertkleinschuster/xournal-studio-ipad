// XSLibrary - the app's file management: a plain folder tree in the app's Documents folder, the same layout as the
// Windows app's project folder (folders, .xopp notes, their PDFs next to them), so a notebook repository looks the
// same on both. The library works on the files directly; the Files app sees the same folder (backup, export) and its
// changes reach the library through XSFolderWatcher.
//
// Rules (as on Windows, docs/library.md): every file and folder is shown (only hidden ones - a leading dot - are
// not); nothing is renamed, moved or deleted along with something else; deleting moves into the app's own trash
// (outside the library, never synced) and can be undone; new notes are named like Xournal++ names them.
//
// Opened folders (Orte): any folder the Files app reaches - iCloud Drive, "Auf meinem iPad", an external drive,
// another app's folder - can be opened as a project folder (docs/library.md). It stays where it is; the library keeps
// a security-scoped bookmark and shows it in its root like a folder of its own. Everything works there as in the
// library: notes, search, tasks, git sync. Removing it from the library forgets the bookmark only.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, XSItemKind) { XSItemFolder, XSItemNote, XSItemPDF, XSItemOther };
typedef NS_ENUM(NSInteger, XSSort) { XSSortName, XSSortDate };

@interface XSItem : NSObject
@property (nonatomic, readonly) NSURL *url;
@property (nonatomic, readonly) XSItemKind kind;
@property (nonatomic, readonly) NSString *name;          // shown: without .xopp
@property (nonatomic, readonly) NSDate *modified;
@property (nonatomic, readonly) unsigned long long size;
@property (nonatomic, readonly) NSString *relativePath;  // from the library's root ("/..." for an opened folder's)
/// An opened folder (a place outside the library, shown in its root).
@property (nonatomic, readonly) BOOL location;
@end

/// Posted (main thread) when something in the library changed - by the app or by another (the Files app).
extern NSNotificationName const XSLibraryDidChange;
/// Posted (main thread) when the app renamed or moved a file or folder: userInfo XSMovedFrom / XSMovedTo (NSURL). A
/// folder shown follows its new name instead of pointing at a path that is gone.
extern NSNotificationName const XSLibraryItemMoved;
extern NSString *const XSMovedFrom;
extern NSString *const XSMovedTo;

@interface XSLibrary : NSObject

@property (class, nonatomic, readonly) XSLibrary *shared;
@property (nonatomic, readonly) NSURL *root;
/// The opened folders (bookmarks resolved, access started), by name.
@property (nonatomic, readonly) NSArray<NSURL *> *locations;
/// The library's root and the opened folders: where everything of the library is (search, tasks, sync).
@property (nonatomic, readonly) NSArray<NSURL *> *roots;
/// The root (library or opened folder) a file or folder is in; nil: none.
- (nullable NSURL *)rootOf:(NSURL *)url;
/// Opens a folder chosen in the Files app as a project folder (its bookmark kept); NO with an error when it cannot be
/// kept or is in the library already.
- (BOOL)addLocation:(NSURL *)folder error:(NSError **)error;
/// Forgets an opened folder (nothing in it is touched).
- (void)removeLocation:(NSURL *)folder;

- (NSArray<XSItem *> *)itemsIn:(NSURL *)folder sort:(XSSort)sort;
/// Every note and PDF whose name contains the text (case and diacritics ignored), the whole library.
- (NSArray<XSItem *> *)search:(NSString *)text;
- (NSArray<XSItem *> *)recents;
- (NSArray<XSItem *> *)favorites;
- (nullable XSItem *)itemAt:(NSURL *)url;
/// Every folder (root first, then depth-first by name) - for "Verschieben nach…".
- (NSArray<NSURL *> *)allFolders;

- (nullable NSURL *)newNoteIn:(NSURL *)folder error:(NSError **)error;
- (nullable NSURL *)newFolderIn:(NSURL *)folder error:(NSError **)error;
- (nullable NSURL *)rename:(XSItem *)item to:(NSString *)name error:(NSError **)error;
- (nullable NSURL *)duplicate:(XSItem *)item error:(NSError **)error;
/// Moves items into folder; the new URLs (items already there or a folder into itself are skipped).
- (NSArray<NSURL *> *)move:(NSArray<XSItem *> *)items to:(NSURL *)folder error:(NSError **)error;
/// Moves items into the trash; a token for undoTrash.
- (nullable id)trash:(NSArray<XSItem *> *)items error:(NSError **)error;
- (void)undoTrash:(id)token;
/// "Änderungen verwerfen": copies of `copies` (the current versions of files about to be overwritten) and the files
/// `files` (about to be removed) go into the trash; a token for undoTrash (which puts the copies back over whatever is
/// at their places then, and the files back). All or nothing. Any thread.
- (nullable id)keepCopiesOf:(NSArray<NSURL *> *)copies andTrash:(NSArray<NSURL *> *)files error:(NSError **)error;
/// Copies a file from outside (share sheet, import, drag and drop) into folder; a PDF also gets its note.
/// Returns the note to open (or the copied file).
- (nullable NSURL *)import:(NSURL *)source into:(NSURL *)folder error:(NSError **)error;
/// Copies a file (an export) into a folder of the library under a free name; nothing else happens with it.
- (nullable NSURL *)saveCopyOf:(NSURL *)file into:(NSURL *)folder error:(NSError **)error;
/// The note for a PDF in the library: a new one next to it, named after it.
- (nullable NSURL *)noteForPDF:(NSURL *)pdf error:(NSError **)error;

- (BOOL)isFavorite:(XSItem *)item;
- (void)setFavorite:(BOOL)favorite item:(XSItem *)item;
- (void)noteOpened:(NSURL *)url;
/// A file as settings and window state keep it (relative to the library, absolute in an opened folder), and back.
- (NSString *)storedPathOf:(NSURL *)url;
- (NSURL *)urlOfStoredPath:(NSString *)path;
/// The page a note was left at (0-based; 0 when unknown): it opens there again (as the Windows app keeps a position per
/// document). Follows renames and moves.
- (NSInteger)lastPageOf:(NSURL *)note;
- (void)setLastPage:(NSInteger)page of:(NSURL *)note;

/// A free name in folder: "Name.ext", else "Name (2).ext", ...
- (NSURL *)freeURLIn:(NSURL *)folder name:(NSString *)name extension:(NSString *)extension;

@end

NS_ASSUME_NONNULL_END
