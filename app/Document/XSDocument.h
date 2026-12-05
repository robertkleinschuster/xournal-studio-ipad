// XSDocument - one open .xopp: the shared core's XoppDocument, its pages' ink layers (XSInkStore), undo, and saving.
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

/// Saves now if anything changed (async; the completion runs on the main thread).
- (void)saveWithCompletion:(nullable void (^)(BOOL ok))completion;
/// The file moved (renamed in the library while open).
- (void)setURL:(NSURL *)url;
/// Appends a graph page of the last page's size.
- (void)addPage;

@end

NS_ASSUME_NONNULL_END
