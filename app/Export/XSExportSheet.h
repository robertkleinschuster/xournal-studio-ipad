// XSExportSheet - "Teilen und exportieren": the format (PDF or the note as .xopp), for a PDF the pages (all, the page
// in sight, a range such as "1–3, 5"), and where it goes - the share sheet (AirDrop, Mail, other apps, "In Dateien
// sichern" among them), "In Dateien sichern …" directly, or, for a PDF, a folder of the library ("In der Bibliothek
// sichern …"). Nothing has to leave the app through the Files app; the export itself is XSExporter's.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSExportSheet : UITableViewController
/// The sheet in a navigation controller, presented as a popover (set its anchor) that becomes a sheet in compact width.
/// `currentPage` -1: no page in sight (exported from the library).
+ (UIViewController *)sheetForNote:(NSURL *)note currentPage:(NSInteger)currentPage pageCount:(NSInteger)pageCount;
@end

NS_ASSUME_NONNULL_END
