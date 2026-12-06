// XSDocument - one open .xopp: the core's XoppDocument, its pages' ink layers (XSInkStore), undo, and saving.
//
// Saving is automatic and crash-safe: a change schedules a save 2 s later (and leaving the document, the app going to
// the background save at once); the snapshot is taken on the main thread (it reads the ink), written on a serial queue
// by the core's DocumentFile::Write - "<file>~" first, then renamed over the file, so a crash never leaves half a file.
// Writes are coordinated (NSFileCoordinator) with the Files app, which shows the same folder.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

/// Posted on the main thread when a page's content changed. userInfo: XSPageKey (NSNumber), XSRectKey (NSValue of a
/// CGRect in page units: the changed area), XSAddedKey (@YES when only a stroke was added on top - drawn into the tiles
/// incrementally).
extern NSNotificationName const XSDocumentPageDidChange;
extern NSString *const XSPageKey, *const XSRectKey, *const XSAddedKey;

@interface XSDocument : NSObject

/// Opens a .xopp (gzip or plain XML). Fails with the core's message.
+ (nullable instancetype)openURL:(NSURL *)url error:(NSError **)error;
/// Writes a new note with one graph page (A4) at url (which must not exist).
+ (BOOL)createNoteAt:(NSURL *)url error:(NSError **)error;
/// Writes a new note for the PDF at pdf (a page per PDF page, its size), referring to it by its name next to url.
+ (BOOL)createNoteAt:(NSURL *)url forPDF:(NSURL *)pdf error:(NSError **)error;
/// The name Xournal++ gives a new note now ("2026-12-05-Notiz-19-30").
+ (NSString *)defaultName;

@property (nonatomic, readonly) NSURL *url;
@property (nonatomic, readonly) NSInteger pageCount;
@property (nonatomic, readonly) NSUndoManager *undoManager;
@property (nonatomic, readonly) BOOL hasUnsavedChanges;
/// The background PDF (nil: none or missing).
@property (nonatomic, readonly, nullable) CGPDFDocumentRef pdf;

- (CGSize)sizeOfPage:(NSInteger)index;

/// Saves now if anything changed (async; the completion runs on the main thread). While held for a sync the save
/// waits for -releaseSyncHold (the completion with it).
- (void)saveWithCompletion:(nullable void (^)(BOOL ok))completion;

/// A sync of its workspace starts (XSSyncCenter): pending changes are written now, `ready` runs (main thread) once they
/// are on disk; from then on saves wait until the hold is released.
- (void)holdForSync:(void (^)(void))ready;
/// The sync ended without touching this note (or the user keeps their version): what waited is saved now.
- (void)releaseSyncHold;
/// The sync changed the file and the file wins (the note is opened again from it): nothing of this object is written
/// any more.
- (void)abandonChangesForSync;
/// Writes the note as it is now to another file next to it ("Meine als Kopie speichern"); ignores holds.
- (BOOL)writeCopyTo:(NSURL *)url error:(NSError **)error;
/// The file moved (renamed in the library while open).
- (void)setURL:(NSURL *)url;
/// Appends a graph page of the last page's size.
- (void)addPage;

@end

NS_ASSUME_NONNULL_END
