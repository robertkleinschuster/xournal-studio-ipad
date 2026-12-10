// XSItemCell - one note, PDF, folder or file in the library grid: its thumbnail (or symbol), name, date. Renaming
// happens right in the cell (a text field over the name).
#import <UIKit/UIKit.h>

#import "XSGitBridge.h"

@class XSItem;

NS_ASSUME_NONNULL_BEGIN

@interface XSItemCell : UICollectionViewCell
@property (nonatomic, readonly, nullable) XSItem *item;
- (void)showItem:(XSItem *)item favorite:(BOOL)favorite;
/// The git sync state as a small badge on the card (none: no badge) and in the accessibility label.
- (void)showSync:(XSSyncItemState)state;
/// Starts renaming; `done` gets the new name (nil: cancelled).
- (void)beginRenaming:(void (^)(NSString *_Nullable name))done;
/// The name field is open.
@property (nonatomic, readonly) BOOL renaming;
@end

NS_ASSUME_NONNULL_END
