#import "XSViewHistory.h"

#include "xournal/model/ViewHistory.h"

@implementation XSViewHistory {
    xournal::ViewHistory _history;
}

static xournal::ViewPlace Core(XSViewPlace p) { return {(int)p.page, p.y}; }

- (void)jumpFrom:(XSViewPlace)from to:(XSViewPlace)to { _history.Jump(Core(from), Core(to)); }

- (BOOL)back:(XSViewPlace *)place {
    auto p = _history.Back(Core(*place));
    if (!p) return NO;
    *place = {p->page, (CGFloat)p->y};
    return YES;
}

- (BOOL)forward:(XSViewPlace *)place {
    auto p = _history.Forward(Core(*place));
    if (!p) return NO;
    *place = {p->page, (CGFloat)p->y};
    return YES;
}

- (BOOL)canGoBack { return _history.CanGoBack(); }
- (BOOL)canGoForward { return _history.CanGoForward(); }
- (void)pagesShiftedAt:(NSInteger)page by:(NSInteger)delta { _history.PagesShifted((int)page, (int)delta); }

@end
