// XSFolderPicker - "Verschieben nach…" / "Importieren nach…": the library's folders as an indented list; the chosen
// folder goes to `chosen`. The app's own UI - never the system's document picker.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSFolderPicker : UITableViewController
- (instancetype)initWithTitle:(NSString *)title action:(NSString *)action chosen:(void (^)(NSURL *folder))chosen;
/// In a navigation controller, as a sheet.
+ (UIViewController *)sheetWithTitle:(NSString *)title action:(NSString *)action chosen:(void (^)(NSURL *folder))chosen;
@end

NS_ASSUME_NONNULL_END
