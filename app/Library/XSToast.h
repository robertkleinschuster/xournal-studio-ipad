// XSToast - a short message at the bottom ("2 Objekte gelöscht") with an optional action ("Widerrufen"); it goes by
// itself after a few seconds. Also used for errors that need no decision.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSToast : NSObject
+ (void)show:(NSString *)text in:(UIView *)view action:(nullable NSString *)action handler:(nullable void (^)(void))handler;
@end

NS_ASSUME_NONNULL_END
