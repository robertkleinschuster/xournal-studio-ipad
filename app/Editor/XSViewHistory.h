// XSViewHistory - the core's ViewHistory (Zurück / Vorwärts over jumps) for the editor's Objective-C side.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct { NSInteger page; CGFloat y; } XSViewPlace;   // y: page units from the page's top

@interface XSViewHistory : NSObject
- (void)jumpFrom:(XSViewPlace)from to:(XSViewPlace)to;
/// NO: nowhere to go (`place` unchanged).
- (BOOL)back:(XSViewPlace *)place;
- (BOOL)forward:(XSViewPlace *)place;
@property (nonatomic, readonly) BOOL canGoBack, canGoForward;
/// Pages were inserted, removed or moved: every place forgotten (its page number would name another page).
- (void)clear;
@end

NS_ASSUME_NONNULL_END
