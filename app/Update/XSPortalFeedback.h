// XSPortalFeedback - feedback through the development portal, as TestFlight takes it (the portal's docs/api.md
// "Feedback"): only in portal builds (Info.plist DevPortalURL). After a screenshot the app asks "Feedback senden?";
// XSFeedbackSheet takes a comment and maybe the picture and POSTs <portal>api/apps/<bundle>/feedback. The portal acts on
// it like TestFlight feedback (its feedback agent).
//
// XSPortalToken: a tester's sign-in, kept by the Portal app in the Keychain group <team>.tools.robs.devportal
// (service tools.robs.devportal.tester); nil on the owner's devices, which reach the portal through the tailnet.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString *_Nullable XSPortalToken(void);

@interface XSPortalFeedback : NSObject
+ (void)start;
@end

NS_ASSUME_NONNULL_END
