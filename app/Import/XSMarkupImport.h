// XSMarkupImport - "PDF mit iPad-Anmerkungen importieren" (docs/ipad-markup.md): a PDF marked up on an iPad (Apple's
// markup: PencilKit/PaperKit handwriting, text boxes, stamps) becomes a note - the handwriting as strokes, text boxes
// as texts, everything else that shows something as pictures - on the PDF without that markup. The Windows app's import
// (core/import PdfMarkupImport), the same result. Explicit only: opening a PDF stays as it is. The source is never
// changed.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSMarkupImport : NSObject
/// Writes "<name>.pdf" (without the markup) and "<name>.xopp" into `folder` (free names) in the background; `done` on
/// the main thread with the note and a summary ("12 Handschriften, 1 Text, 2 Bilder"), or an error.
+ (void)importPdf:(NSURL *)source into:(NSURL *)folder
             done:(void (^)(NSURL *_Nullable note, NSString *_Nullable summary, NSError *_Nullable error))done;
@end

NS_ASSUME_NONNULL_END
