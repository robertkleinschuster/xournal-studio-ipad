// XSToast - a short message at the bottom ("2 Objekte gelöscht") with an optional action ("Widerrufen"); it goes by
// itself after a few seconds. Also used for errors that need no decision. It never covers controls at the bottom edge:
// the view controller showing the view (or a navigation controller's top one) can name a view to stay above
// (XSToastPlacement - the editor's compact palette on the iPhone).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@protocol XSToastPlacement <NSObject>
/// A view at the bottom that toasts stay above while it is shown (nil: none).
- (nullable UIView *)toastAvoidedView;
@end

@interface XSToast : NSObject
+ (void)show:(NSString *)text in:(UIView *)view action:(nullable NSString *)action handler:(nullable void (^)(void))handler;
@end

NS_ASSUME_NONNULL_END
