#import "XSTextTool.h"

#import "XSDocument+Core.h"
#import "XSPageView.h"
#import "XSToolSettings.h"
#include "XSPageRenderer.h"

#include "xournal/base/Text.h"

static const CGFloat kTapDistance = 6;   // screen points the Pencil may move for a tap

// The Windows family names the core's TextEdit takes (written as Pango's "Sans", "Serif", "Monospace").
static std::wstring FamilyOf(XSTextFont font) {
    switch (font) {
        case XSTextFontSerif: return L"Times New Roman";
        case XSTextFontMono: return L"Courier New";
        default: return L"Arial";
    }
}

static xournal::Color ColorOf(UIColor *c) {
    CGFloat r, g, b, a;
    [c getRed:&r green:&g blue:&b alpha:&a];
    return {0xFF, (uint8_t)lround(r * 255), (uint8_t)lround(g * 255), (uint8_t)lround(b * 255)};
}

@interface XSTextTool () <UITextViewDelegate>
@end

@implementation XSTextTool {
    __weak id<XSEditorHost> _host;
    UITouch *_touch;
    CGPoint _touchStart;
    XSPageView *_page;               // the page of the text being edited
    xournal::XmlElementPtr _text;    // the text being edited; null: a new one
    xournal::TextEdit _edit;         // its font, size, color and place (content: the box's)
    xournal::XoppText _look;         // how it is drawn (bold/italic of an existing text kept)
    UITextView *_box;
}

- (instancetype)initWithHost:(id<XSEditorHost>)host {
    if ((self = [super init])) _host = host;
    return self;
}

- (NSInteger)activePage { return _page ? _page.page : -1; }

#pragma mark - Taps

- (void)pencilBegan:(UITouch *)touch event:(UIEvent *)event onPage:(XSPageView *)page {
    _touch = touch;
    _touchStart = [touch locationInView:nil];
}

- (void)pencilMoved:(UITouch *)touch event:(UIEvent *)event {}

- (void)pencilEnded:(UITouch *)touch event:(UIEvent *)event cancelled:(BOOL)cancelled {
    if (touch != _touch) return;
    _touch = nil;
    CGPoint end = [touch locationInView:nil];
    if (cancelled || hypot(end.x - _touchStart.x, end.y - _touchStart.y) > kTapDistance) return;
    id<XSEditorHost> host = _host;
    XSPageView *page = [host pageViewAtOverlayPoint:[touch locationInView:host.overlayView]];
    if (page) [self tapAt:[touch locationInView:page] onPage:page];
}

- (void)fingerTapAt:(CGPoint)point onPage:(XSPageView *)page { [self tapAt:point onPage:page]; }

- (void)tapAt:(CGPoint)point onPage:(XSPageView *)page {
    BOOL wasEditing = _box != nil;
    [self finish];
    if (wasEditing) return;   // the first tap only finishes the text being edited
    id<XSEditorHost> host = _host;
    xournal::Point p{point.x / page.unit, point.y / page.unit};
    _page = page;
    _text = [host.document textAt:p onPage:page.page];
    XSToolSettings *s = host.settings;
    if (_text) {
        _look = xournal::XoppText::Read(*_text);
        _edit = _look.ToEdit();
        [host.document hide:xournal::Selection{{}, {_text}} onPage:page.page];
    } else {
        _edit = {L"", FamilyOf(s.textFont), [s sizeFor:XSToolText], ColorOf([s colorFor:XSToolText]), p};
        _look = {};
        _look.family = xournal::XoppText::PangoFamily(_edit.windowsFamily);
    }
    [self openBox];
}

#pragma mark - The box

- (void)openBox {
    _box = [UITextView new];
    _box.delegate = self;
    _box.backgroundColor = [UIColor.systemBackgroundColor colorWithAlphaComponent:0.35];
    _box.textContainerInset = UIEdgeInsetsZero;
    _box.textContainer.lineFragmentPadding = 0;
    _box.scrollEnabled = NO;
    _box.layer.borderColor = UIColor.tintColor.CGColor;
    _box.layer.borderWidth = 1;
    _box.autocorrectionType = UITextAutocorrectionTypeNo;
    _box.accessibilityLabel = @"Text";
    _box.text = [NSString stringWithUTF8String:xournal::ToUtf8(_edit.content).c_str()] ?: @"";
    [_host.overlayView addSubview:_box];
    [self layoutBox];
    [_box becomeFirstResponder];
}

// Font and place as the page draws the text, at the current zoom.
- (void)layoutBox {
    if (!_box) return;
    CGFloat scale = _page.unit * _host.zoomScale;
    xournal::XoppText look = _look;
    look.size = _edit.size * scale;
    look.family = xournal::XoppText::PangoFamily(_edit.windowsFamily);
    if (_text && _edit.windowsFamily == _look.ToEdit().windowsFamily) look.family = _look.family;
    CTFontRef font = xs::CreateFont(look);
    _box.font = (__bridge UIFont *)font;
    CFRelease(font);
    xournal::Color c = _edit.color;
    _box.textColor = [UIColor colorWithRed:c.r / 255.0 green:c.g / 255.0 blue:c.b / 255.0 alpha:1];
    CGPoint origin = [_page convertPoint:CGPointMake(_edit.at.x * _page.unit, _edit.at.y * _page.unit) toView:_host.overlayView];
    CGSize fits = [_box sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    CGFloat minWidth = 4 * _box.font.pointSize;
    _box.frame = CGRectMake(origin.x, origin.y, MAX(minWidth, fits.width + _box.font.pointSize), fits.height);
}

- (void)textViewDidChange:(UITextView *)textView { [self layoutBox]; }

- (void)textViewDidEndEditing:(UITextView *)textView {
    if (textView == _box) [self finish];
}

#pragma mark - Editor

- (void)settingsChanged {
    if (!_box) return;
    XSToolSettings *s = _host.settings;
    _edit.color = ColorOf([s colorFor:XSToolText]);
    _edit.size = [s sizeFor:XSToolText];
    _edit.windowsFamily = FamilyOf(s.textFont);
    [self layoutBox];
}

- (void)viewportChanged { [self layoutBox]; }

// Writes the text (one undo step) and lets the box go once the tiles show it.
- (void)finish {
    UITextView *box = _box;
    if (!box) return;
    _box = nil;
    box.delegate = nil;
    box.editable = NO;
    [box resignFirstResponder];
    id<XSEditorHost> host = _host;
    XSDocument *doc = host.document;
    XSPageView *page = _page;
    NSInteger index = page.currentIndex;   // pages may have moved meanwhile (the navigator)
    xournal::TextEdit edit = _edit;
    edit.content = xournal::FromUtf8(box.text.UTF8String ?: "");
    if (index == NSNotFound) {
        // the page was removed: nothing to write
    } else if (_text) {
        [doc applyText:edit to:_text onPage:index];
        [doc unhidePage:index];
    } else {
        [doc addText:edit onPage:index];
    }
    [host toolChangedDocument];
    _text = nullptr;
    _page = nil;
    if (page) [page whenTilesCurrent:^{ [box removeFromSuperview]; }];
    else [box removeFromSuperview];
}

@end
