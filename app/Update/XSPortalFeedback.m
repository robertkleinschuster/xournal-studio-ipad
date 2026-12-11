#import "XSPortalFeedback.h"
#import "XSFeedbackSheet.h"
#import <Security/Security.h>
#import <UIKit/UIKit.h>

NSString *XSPortalToken(void) {
    NSString *prefix = NSBundle.mainBundle.infoDictionary[@"AppIdentifierPrefix"];
    if (![prefix isKindOfClass:NSString.class] || !prefix.length) return nil;
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: @"tools.robs.devportal.tester",
        (__bridge id)kSecAttrAccount: @"token",
        (__bridge id)kSecAttrAccessGroup: [prefix stringByAppendingString:@"tools.robs.devportal"],
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    NSData *data = CFBridgingRelease(result);
    if (status != errSecSuccess || ![data isKindOfClass:NSData.class]) return nil;
    NSString *token = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return token.length ? token : nil;
}

@implementation XSPortalFeedback

+ (void)start {
    NSString *portal = NSBundle.mainBundle.infoDictionary[@"DevPortalURL"];
    if (![portal isKindOfClass:NSString.class] || !portal.length) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(screenshot:)
            name:UIApplicationUserDidTakeScreenshotNotification object:nil];
    });
}

+ (void)screenshot:(NSNotification *)notification {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive || ![scene isKindOfClass:UIWindowScene.class]) continue;
        UIWindow *window = ((UIWindowScene *)scene).keyWindow;
        UIViewController *top = window.rootViewController;
        while (top.presentedViewController) top = top.presentedViewController;
        if (!top || top.isBeingDismissed || [top isKindOfClass:UIAlertController.class] ||
            [top isKindOfClass:XSFeedbackSheet.class] ||
            ([top isKindOfClass:UINavigationController.class] && [((UINavigationController *)top).topViewController isKindOfClass:XSFeedbackSheet.class])) return;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:window.bounds.size];
        UIImage *snapshot = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:NO];
        }];
        UIAlertController *ask = [UIAlertController alertControllerWithTitle:@"Feedback senden?"
            message:@"Das Bildschirmfoto mit einem Kommentar an den Entwickler schicken." preferredStyle:UIAlertControllerStyleAlert];
        [ask addAction:[UIAlertAction actionWithTitle:@"Nicht jetzt" style:UIAlertActionStyleCancel handler:nil]];
        [ask addAction:[UIAlertAction actionWithTitle:@"Feedback senden" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            XSFeedbackSheet *sheet = [[XSFeedbackSheet alloc] initWithSnapshot:snapshot];
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:sheet];
            nav.modalPresentationStyle = UIModalPresentationFormSheet;
            [top presentViewController:nav animated:YES completion:nil];
        }]];
        [top presentViewController:ask animated:YES completion:nil];
        return;
    }
}

@end
