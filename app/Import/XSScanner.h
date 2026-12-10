// XSScanner - paper scanned with the camera (VisionKit's document camera: edges found, perspective corrected) into a
// PDF: one page per scan, each the scan's proportions at A4 width, the picture as JPEG (at most 2480 px on the long
// edge, the app's limit for pictures). The PDF has no text layer; the search reads it like any scanned PDF (docs/pdf.md).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSScanner : NSObject
/// Whether this device has the document camera.
+ (BOOL)available;
/// Presents the document camera from `host`; the scan is written as a PDF to `pdf`, then `done` runs with the number of
/// pages (main thread). Not called when cancelled; 0 pages and `error` when writing failed.
+ (void)scanFrom:(UIViewController *)host into:(NSURL *)pdf done:(void (^)(NSInteger pages, NSError *_Nullable error))done;
@end

NS_ASSUME_NONNULL_END
