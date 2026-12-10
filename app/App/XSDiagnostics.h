// XSDiagnostics - what went wrong, kept on the device (as the Windows app's errors.log): the core's and the app's
// log in Library/Logs/xournal.log (the last two of 2 MB each), every error also in Library/Logs/errors.log, an
// Objective-C exception that ends the app with its call stack, and the crash and hang reports iOS hands over on the
// next launch (MetricKit) as JSON in Library/Logs/Diagnosen. Nothing leaves the device by itself: "Fehlerprotokoll
// teilen…" (library, Sortieren menu) shares the files - with the user's choice of where.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// An error of the app (Objective-C code) into the log and errors.log, as the core's errors go.
#ifdef __cplusplus
extern "C"
#endif
void XSLogError(NSString *text);

@interface XSDiagnostics : NSObject
/// At launch, first thing.
+ (void)start;
/// The files to share (those that exist).
+ (NSArray<NSURL *> *)files;
/// A share sheet with the files (nil: nothing logged yet).
+ (nullable UIViewController *)shareSheetFrom:(UIBarButtonItem *_Nullable)item;
@end

NS_ASSUME_NONNULL_END
