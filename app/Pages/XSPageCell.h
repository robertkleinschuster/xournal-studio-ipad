// XSPageCell - one page in the page navigator: its thumbnail (aspect kept, a shadow like the editor's pages), its
// number, and a tinted frame when it is the page in sight.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSPageCell : UICollectionViewCell
@property (nonatomic) NSInteger page;
- (void)showImage:(nullable UIImage *)image aspect:(CGFloat)heightPerWidth;
- (void)showNumber:(NSInteger)number current:(BOOL)current;
@end

NS_ASSUME_NONNULL_END
