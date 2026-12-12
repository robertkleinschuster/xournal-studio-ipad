// XSDocument - one open .xopp: the core's XoppDocument, its pages' ink layers (the core's InkStore), undo, and saving.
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
/// Posted on the main thread when pages were inserted, removed or moved (the editor lays them out again). userInfo:
/// XSPageKey - the page to show (the one inserted, moved, or the one after a removed page).
extern NSNotificationName const XSDocumentPagesDidChange;
/// Posted on the main thread when another app or device changed the note's file while it is open (-watchFile: the
/// Files app, iCloud Drive, another app's folder); this app's own saves never post it.
extern NSNotificationName const XSDocumentChangedOutside;

/// What a new page shows (the page navigator's "Seite einfügen").
typedef NS_ENUM(NSInteger, XSNewPage) {
    XSNewPageBlank,        // the document's ruling (its last ruled page's), the model page's size
    XSNewPageSameRuling,   // the model page's background exactly (also a PDF page or a picture)
};

@class XSColorPalette;

@interface XSDocument : NSObject <NSFilePresenter>

/// Opens a .xopp (gzip or plain XML). Fails with the core's message.
+ (nullable instancetype)openURL:(NSURL *)url error:(NSError **)error;
/// The open note watches its file (NSFilePresenter): changes by others post XSDocumentChangedOutside, a move by
/// another app follows (url). The editor watches while it shows the note; -stopWatchingFile before letting it go (the
/// coordinator holds a watching document).
- (void)watchFile;
- (void)stopWatchingFile;
/// The same off the main thread (reading, a download from iCloud, drawing a PDF's annotations in take their time; the
/// UI must not freeze): `done` on the main thread.
+ (void)openURL:(NSURL *)url done:(void (^)(XSDocument *_Nullable document, NSError *_Nullable error))done;
/// Writes a new note with one graph page (A4) at url (which must not exist).
+ (BOOL)createNoteAt:(NSURL *)url error:(NSError **)error;
/// Writes a new note for the PDF at pdf (a page per PDF page, its size), referring to it by its name next to url.
+ (BOOL)createNoteAt:(NSURL *)url forPDF:(NSURL *)pdf error:(NSError **)error;
/// The name Xournal++ gives a new note now ("2026-12-05-Notiz-19-30").
+ (NSString *)defaultName;

/// Optional active palette snapshot, autosaved independently of drawing undo.
@property (nonatomic, strong, nullable) XSColorPalette *colorPalette;
@property (nonatomic, readonly) NSURL *url;
@property (nonatomic, readonly) NSInteger pageCount;
@property (nonatomic, readonly) NSUndoManager *undoManager;
@property (nonatomic, readonly) BOOL hasUnsavedChanges;
/// The background PDF (nil: none or missing).
@property (nonatomic, readonly, nullable) CGPDFDocumentRef pdf;

/// Pages of the background PDF (0: none or missing).
@property (nonatomic, readonly) NSInteger pdfPageCount;
/// The background PDF's file (nil: the note has none; it may be missing).
@property (nonatomic, readonly, nullable) NSURL *pdfURL;
/// The background PDF's page a page shows (0-based; -1: not a PDF page).
- (NSInteger)pdfPageOfPage:(NSInteger)index;
/// The first page showing the PDF's page `pdfPage` (NSNotFound: none does).
- (NSInteger)pageShowingPdfPage:(NSInteger)pdfPage;

- (CGSize)sizeOfPage:(NSInteger)index;
/// A page's identity: stays with the page when pages move (thumbnails, undo).
- (uint64_t)idOfPage:(NSInteger)index;
/// The page with that identity now, NSNotFound when it is not in the document (removed).
- (NSInteger)indexOfPageID:(uint64_t)pageID;
/// Counts the page's changes (a thumbnail of an older revision is out of date).
- (NSUInteger)revisionOfPage:(NSInteger)index;

/// Saves now if anything changed (async; the completion runs on the main thread). While held for a sync the save
/// waits for -releaseSyncHold (the completion with it).
- (void)saveWithCompletion:(nullable void (^)(BOOL ok))completion;

/// A sync of its workspace starts (XSSyncCenter): pending changes are written now, `ready` runs (main thread) once they
/// are on disk; from then on saves wait until the hold is released.
- (void)holdForSync:(void (^)(void))ready;
/// The sync ended without touching this note (or the user keeps their version): what waited is saved now.
- (void)releaseSyncHold;
/// Holds the saves as -holdForSync: does, without saving first (the file on disk is someone else's version the user
/// has not decided about yet); -releaseSyncHold ends it.
- (void)holdSaves;
/// The sync changed the file and the file wins (the note is opened again from it): nothing of this object is written
/// any more.
- (void)abandonChangesForSync;
/// Writes the note as it is now to another file next to it ("Meine als Kopie speichern"); ignores holds.
- (BOOL)writeCopyTo:(NSURL *)url error:(NSError **)error;
/// The file moved (renamed in the library while open).
- (void)setURL:(NSURL *)url;

@end

/// Page edits (XSDocument+Pages.mm), each one undo step.
@interface XSDocument (Pages)
/// Inserts a new page so that it becomes page `index`, made like page `model`.
- (void)insertPage:(XSNewPage)kind like:(NSInteger)model at:(NSInteger)index;
/// The paper of a page with a solid background - upstream's style "plain", "graph", "ruled", "dotted", ... - nil for a
/// PDF or picture page.
- (nullable NSString *)paperOfPage:(NSInteger)index;
/// "Hintergrund": the page's paper style (as the Windows app's Seite -> Hintergrund: only the style attribute; color and
/// ruling parameters stay). One undo step; NO for a PDF or picture page.
- (BOOL)setPaper:(NSString *)style ofPage:(NSInteger)index;
/// Inserts a page showing page `pdfPage` (0-based) of the background PDF, its size.
- (void)insertPDFPage:(NSInteger)pdfPage at:(NSInteger)index;
/// Inserts pages of another PDF or note (`source`: .pdf or .xopp; `pages`: 0-based, in that order) so that the first
/// becomes page `index`, as Xournal Studio for Windows does (docs/pdf.md): a note has one background PDF, so PDF pages
/// not in it are appended to its end (written between syncs; a note without PDF takes the source's PDF); a note's
/// pages come with everything on them. The pages are one undo step (appended PDF pages stay). `done` (main thread):
/// nil, or why nothing was inserted.
- (void)insertPagesOf:(NSURL *)source pages:(NSArray<NSNumber *> *)pages at:(NSInteger)index
                 done:(void (^)(NSString *_Nullable error))done;
/// Moves page `from` so that it becomes page `to`.
- (void)movePageFrom:(NSInteger)from to:(NSInteger)to;
/// Removes a page with everything on it; NO for the only page.
- (BOOL)deletePage:(NSInteger)index;
@end

/// Pictures (XSDocument+Pictures.mm).
@interface XSDocument (Pictures)
/// Writes a new note with one page showing a picture (encoded data, PNG or JPEG): the page has the picture's
/// proportions and fits into A4 (portrait or landscape as the picture), plain white, the picture covering it.
+ (BOOL)createNoteAt:(NSURL *)url withPicture:(NSData *)data pixelSize:(CGSize)pixels error:(NSError **)error;
/// Puts a picture (encoded PNG/JPEG data of that many pixels) on a page, covering `bounds` (page units), on top
/// (undoable).
- (void)addPicture:(NSData *)data pixelSize:(CGSize)pixels bounds:(CGRect)bounds toPage:(NSInteger)index;
/// "PDF-Bereich als Bild kopieren": the part `rect` (page units) of the page's background PDF as a picture - the app's
/// clipboard data (an <image> the rectangle's size; pasted with the lasso's "Einfügen") and the PNG (for other apps
/// and "Bild aus Zwischenablage"). Nil when the page shows no PDF page there.
- (nullable NSData *)clipOfPdfArea:(CGRect)rect onPage:(NSInteger)index png:(NSData *_Nullable *_Nullable)png;
@end

NS_ASSUME_NONNULL_END
