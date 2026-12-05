// XSUpdateBanner - "Neue Version 0.2 (31)" above the library when the portal offers another build: the release notes
// and "Installieren" (iOS asks, then replaces the app; the library stays). Hidden until there is an update; "Später"
// hides it until the next start.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSUpdateBanner : UIView
/// Pins itself below `top` in `view` and insets the scroll view while shown.
- (void)attachTo:(UIView *)view below:(NSLayoutYAxisAnchor *)top scrollView:(UIScrollView *)scrollView;
@end

NS_ASSUME_NONNULL_END
