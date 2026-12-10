// XSLibraryViewController - one folder of the library as a grid (thumbnails, names, dates), or, at the root, the
// whole library's recent notes and favorites too. Everything happens here, without the system's pickers: new note,
// new folder, import, rename in place, duplicate, move ("Verschieben nach…" or by drag and drop onto a folder),
// delete with undo, select several, sort, search the whole library.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// A window showing a note (userInfo: "note" as XSLibrary storedPathOf:, "page"): a new window, a dragged note, a
/// window brought back after a relaunch.
static NSString *const XSNoteActivityType = @"tools.robs.xournalstudio.note";

@interface XSLibraryViewController : UIViewController
/// The activity of a window showing the note at a page (-1: where it was left).
+ (NSUserActivity *)activityForNote:(NSURL *)url page:(NSInteger)page;
/// "In neuem Fenster öffnen" (or its window brought forward when it is open in one).
- (void)openInNewWindow:(NSURL *)url;
- (instancetype)initWithFolder:(NSURL *)folder;
@property (nonatomic, readonly) NSURL *folder;
/// Opens a note (or a PDF: its new note) in the editor.
- (void)openURL:(NSURL *)url;
/// Opens a note at a page (a search hit; -1: where it starts).
- (void)openURL:(NSURL *)url page:(NSInteger)page;
/// "Schnellnotiz": a new note in the folder shown, opened ready to write (also on the iPhone, where notes otherwise
/// open in the viewer). The home screen's quick action does the same in the library's root.
- (void)quickNote;
/// A file from outside (share sheet, Files): asks for the folder in the app's own picker, copies it there, opens it.
- (void)importFromOutside:(NSArray<NSURL *> *)urls;
@end

NS_ASSUME_NONNULL_END
