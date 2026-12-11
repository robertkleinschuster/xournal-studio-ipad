#import "XSUpdateCheck.h"
#import "XSPortalFeedback.h"

#import <UIKit/UIKit.h>

NSNotificationName const XSUpdateAvailable = @"XSUpdateAvailable";

static const NSTimeInterval kEvery = 30 * 60;
static const NSTimeInterval kTimeout = 10;

@interface XSUpdate ()
@property (nonatomic, readwrite) NSString *version, *build;
@property (nonatomic, readwrite, nullable) NSString *notes;
@property (nonatomic, readwrite) NSURL *install;
@end
@implementation XSUpdate

+ (NSURL *)safariURLFor:(NSURL *)https {
    if (![https.scheme isEqualToString:@"https"] || !https.host.length || https.user || https.query || https.fragment) return nil;
    NSString *s = https.absoluteString;
    if (![s hasPrefix:@"https://"] || [s rangeOfString:@"?"].location != NSNotFound || [s rangeOfString:@"#"].location != NSNotFound) return nil;
    return [NSURL URLWithString:[@"x-safari-https://" stringByAppendingString:[s substringFromIndex:8]]];
}

- (void)openInstall {
    NSURL *page = self.install, *safari = [XSUpdate safariURLFor:page];
    void (^plain)(void) = ^{ [UIApplication.sharedApplication openURL:page options:@{} completionHandler:nil]; };
    if (!safari) { plain(); return; }
    [UIApplication.sharedApplication openURL:safari options:@{} completionHandler:^(BOOL ok) {
        NSLog(@"xournal: update: %@ %@", ok ? @"opened" : @"could not open", safari);
        if (!ok) plain();   // older iOS: the https page
    }];
}
@end

static XSUpdate *gAvailable;
static NSDate *gLast;

@implementation XSUpdateCheck

+ (XSUpdate *)available { return gAvailable; }

+ (NSComparisonResult)compareBuild:(NSString *)a with:(NSString *)b {
    NSArray *x = [a componentsSeparatedByString:@"."], *y = [b componentsSeparatedByString:@"."];
    for (NSUInteger i = 0; i < MAX(x.count, y.count); i++) {
        NSInteger p = i < x.count ? [x[i] integerValue] : 0, q = i < y.count ? [y[i] integerValue] : 0;
        if (p != q) return p < q ? NSOrderedAscending : NSOrderedDescending;
    }
    return NSOrderedSame;
}

+ (void)start {
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(check)
                                                 name:UIApplicationDidBecomeActiveNotification object:nil];
    [self check];
}

+ (void)check {
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    NSString *portal = info[@"DevPortalURL"], *bundle = NSBundle.mainBundle.bundleIdentifier, *mine = info[@"CFBundleVersion"];
    if (![portal isKindOfClass:NSString.class] || !portal.length || !bundle || !mine) return;
    if (gLast && -[gLast timeIntervalSinceNow] < kEvery) return;
    gLast = [NSDate date];
    // ?installed=: this device's build, which the portal records per device (its catalog shows who runs what)
    NSString *installed = [mine stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@api/apps/%@?installed=%@", portal, bundle, installed ?: @""]];
    if (!url) return;
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = kTimeout;
    config.timeoutIntervalForResource = kTimeout;
    config.waitsForConnectivity = NO;
    config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    NSString *token = XSPortalToken();
    if (token) [request setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [session finishTasksAndInvalidate];
        // anything but 200 with the contract's fields: no update (not_ready, not_allowed, not_published, offline)
        if (error || ((NSHTTPURLResponse *)response).statusCode != 200 || !data) return;
        NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![j isKindOfClass:NSDictionary.class]) return;
        NSString *build = j[@"build"], *version = j[@"version"], *page = j[@"page"];
        id notes = j[@"notes"];
        if (![build isKindOfClass:NSString.class] || ![version isKindOfClass:NSString.class] || ![page isKindOfClass:NSString.class]) return;
        if (![j[@"bundle"] isEqual:bundle] || [self compareBuild:build with:mine] == NSOrderedSame) return;
        // <page>/install redirects to the itms-services link: opened in Safari, iOS installs at once
        // (an app opening the itms-services link itself leaves the install pending while it stays in front)
        NSURL *link = [NSURL URLWithString:[page stringByAppendingString:@"/install"]];
        if (!link || ![link.scheme isEqualToString:@"https"]) return;
        XSUpdate *u = [XSUpdate new];
        u.version = version;
        u.build = build;
        u.notes = [notes isKindOfClass:NSString.class] ? notes : nil;
        u.install = link;
        dispatch_async(dispatch_get_main_queue(), ^{
            gAvailable = u;
            [[NSNotificationCenter defaultCenter] postNotificationName:XSUpdateAvailable object:u];
        });
    }] resume];
}

@end
