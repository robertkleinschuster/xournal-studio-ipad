// A window (the iPad has as many as the user opens: "In neuem Fenster öffnen", a note dragged to the screen's edge,
// Split View - an exercise next to the notes): the library at its root, a note on top when the window is a note's; files handed to the app (share sheet "In Xournal Studio öffnen", the
// Files app) are imported into a folder the user picks in the app.
#import <UIKit/UIKit.h>

@interface XSSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
