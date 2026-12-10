// XSExporter - a note leaves the app as a file to share or save: a PDF (vector: the background PDF page drawn as PDF,
// strokes as paths with their per-segment widths, highlighters transparent, texts as text, pictures embedded - the
// editor's renderer drawing into a Core Graphics PDF context), or a portable copy of the .xopp with its PDF (and
// picture backgrounds) next to it, referring to them by name (PortableCopy).
//
// Exports are written into the app's Caches folder (Caches/Export), never into the library: they are not part of the
// synced workspace unless the user saves one there. Each export removes the one before; launching the app removes
// what is left.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// XSExportIpad: "Für iPad (bearbeitbares PDF)" - the Windows app's iPad export (core/import IpadExport, docs/ipad-markup.md):
/// the pen strokes as Apple's ink annotations the iPad's markup edits, everything else as standard annotations.
typedef NS_ENUM(NSInteger, XSExportFormat) { XSExportPDF, XSExportNote, XSExportIpad };

@interface XSExporter : NSObject
+ (void)removeOldExports;
/// What the iPad export would leave out (elements the iPad has no counterpart for), counted in the background; `done` on
/// the main thread.
+ (void)ipadOmissionsOf:(NSURL *)note done:(void (^)(NSInteger omitted))done;
/// Exports the note as saved (the editor saves before): a PDF of `pages` (0-based; nil: all) or the note with its
/// files. Runs in the background; `done` on the main thread with the files (the PDF or the .xopp first) or an error.
+ (void)exportNote:(NSURL *)note format:(XSExportFormat)format pages:(nullable NSIndexSet *)pages
              done:(void (^)(NSArray<NSURL *> *_Nullable files, NSError *_Nullable error))done;
@end

NS_ASSUME_NONNULL_END
