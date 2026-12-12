#import <UIKit/UIKit.h>
@class XSToolSettings;

NS_ASSUME_NONNULL_BEGIN
@interface XSColorPaletteSheet : UITableViewController
- (instancetype)initWithSettings:(XSToolSettings *)settings changed:(void (^)(void))changed;
@end
NS_ASSUME_NONNULL_END
