// XSLibraryViewController - one folder of the library as a grid (thumbnails, names, dates), or, at the root, the
// whole library's recent notes and favorites too. Everything happens here, without the system's pickers: new note,
// new folder, import, rename in place, duplicate, move ("Verschieben nach…" or by drag and drop onto a folder),
// delete with undo, select several, sort, search the whole library.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSLibraryViewController : UIViewController
- (instancetype)initWithFolder:(NSURL *)folder;
@property (nonatomic, readonly) NSURL *folder;
/// Opens a note (or a PDF: its new note) in the editor.
- (void)openURL:(NSURL *)url;
/// Opens a note at a page (a search hit; -1: where it starts).
- (void)openURL:(NSURL *)url page:(NSInteger)page;
/// A file from outside (share sheet, Files): asks for the folder in the app's own picker, copies it there, opens it.
- (void)importFromOutside:(NSArray<NSURL *> *)urls;
@end

NS_ASSUME_NONNULL_END
