// The one window: the library at its root; files handed to the app (share sheet "In Xournal Studio öffnen", the
// Files app) are imported into a folder the user picks in the app.
#import <UIKit/UIKit.h>

@interface XSSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
