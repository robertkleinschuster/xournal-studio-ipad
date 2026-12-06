// Pictures onto the page in sight: from Photos, from Files, from the clipboard (the menu, or Cmd-V with a keyboard)
// and by drag and drop (onto the page under the drop). Each picture becomes an <image> on the page's top layer, placed
// as the Windows app places a pasted picture (PicturePlacement) - one undo step per picture.
#import "XSEditorViewController+Private.h"

#import "XSPageView.h"
#import "XSPicture.h"
#import "XSPicturePicker.h"
#import "XSToast.h"

#include "xournal/model/PicturePlacement.h"

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface XSEditorViewController (PictureDrop) <UIDropInteractionDelegate>
@end

@implementation XSEditorViewController (Pictures)

- (UIMenu *)pictureMenu {
    __weak XSEditorViewController *weakSelf = self;
    UIAction *photos = [UIAction actionWithTitle:@"Bild aus Fotos" image:[UIImage systemImageNamed:@"photo.on.rectangle"] identifier:nil
                                         handler:^(UIAction *a) { [weakSelf choosePictures:YES]; }];
    UIAction *files = [UIAction actionWithTitle:@"Bild aus Dateien" image:[UIImage systemImageNamed:@"folder"] identifier:nil
                                        handler:^(UIAction *a) { [weakSelf choosePictures:NO]; }];
    UIDeferredMenuElement *clip = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
        UIAction *paste = [UIAction actionWithTitle:@"Bild aus Zwischenablage" image:[UIImage systemImageNamed:@"doc.on.clipboard"]
                                         identifier:nil handler:^(UIAction *a) { [weakSelf paste:nil]; }];
        if (![XSPicturePicker clipboardHasPicture]) paste.attributes = UIMenuElementAttributesDisabled;
        completion(@[paste]);
    }];
    return [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[photos, files, clip]];
}

- (void)choosePictures:(BOOL)fromPhotos {
    __weak XSEditorViewController *weakSelf = self;
    NSInteger page = self.currentPage;
    CGPoint center = [self visibleCenterOfPage:page];
    _picturePicker = [[XSPicturePicker alloc] initWithPresenter:self multiple:YES done:^(NSArray<XSPicture *> *pictures) {
        XSEditorViewController *s = weakSelf;
        if (!s) return;
        s->_picturePicker = nil;
        [s place:pictures onPage:page at:center];
    }];
    if (fromPhotos) [_picturePicker chooseFromPhotos]; else [_picturePicker chooseFromFiles];
}

// The middle of the page's part in sight (page units): where a picture from a menu goes.
- (CGPoint)visibleCenterOfPage:(NSInteger)page {
    CGRect f = [self frameOfPage:page];
    CGSize size = [self.document sizeOfPage:page];
    if (CGRectIsNull(f) || f.size.width <= 0) return CGPointMake(size.width / 2, size.height / 2);
    CGRect visible = CGRectIntersection(f, (CGRect){_scroll.contentOffset, _scroll.bounds.size});
    if (CGRectIsNull(visible)) visible = f;
    CGFloat k = size.width / f.size.width;
    return CGPointMake((CGRectGetMidX(visible) - f.origin.x) * k, (CGRectGetMidY(visible) - f.origin.y) * k);
}

- (void)place:(NSArray<XSPicture *> *)pictures onPage:(NSInteger)page at:(CGPoint)center {
    if (!pictures.count || ![self editable] || page < 0 || page >= self.document.pageCount) return;
    CGSize size = [self.document sizeOfPage:page];
    CGFloat step = 0;
    for (XSPicture *p in pictures) {   // several: each a little lower and to the right, so all can be seen
        auto r = xournal::PlacePicture({p.pixelSize.width, p.pixelSize.height}, {size.width, size.height},
                                       {center.x + step, center.y + step});
        [self.document addPicture:p.data pixelSize:p.pixelSize bounds:CGRectMake(r.x, r.y, r.width, r.height) toPage:page];
        step += 24;
    }
    [self updateUndo];
}

#pragma mark - Paste

- (BOOL)canBecomeFirstResponder { return YES; }

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    if (action == @selector(paste:)) return [self editable] && [XSPicturePicker clipboardHasPicture];
    return [super canPerformAction:action withSender:sender];
}

- (void)paste:(id)sender {
    if (![self editable]) return;
    __weak XSEditorViewController *weakSelf = self;
    NSInteger page = self.currentPage;
    CGPoint center = [self visibleCenterOfPage:page];
    [XSPicturePicker picturesFromClipboard:^(NSArray<XSPicture *> *pictures) {
        XSEditorViewController *s = weakSelf;
        if (!pictures.count) [XSToast show:@"In der Zwischenablage ist kein Bild." in:s.view action:nil handler:nil];
        [s place:pictures onPage:page at:center];
    }];
}

#pragma mark - Drag and drop

- (void)setupPictureDrop {
    [_scroll addInteraction:[[UIDropInteraction alloc] initWithDelegate:self]];
}

@end

@implementation XSEditorViewController (PictureDrop)

- (BOOL)dropInteraction:(UIDropInteraction *)interaction canHandleSession:(id<UIDropSession>)session {
    return [self editable] && [session hasItemsConformingToTypeIdentifiers:@[UTTypeImage.identifier]];
}

- (UIDropProposal *)dropInteraction:(UIDropInteraction *)interaction sessionDidUpdate:(id<UIDropSession>)session {
    return [[UIDropProposal alloc] initWithDropOperation:[self pageIndexAt:[session locationInView:_scroll]] >= 0 ? UIDropOperationCopy : UIDropOperationForbidden];
}

// The page under a point of the scroll view, -1: none.
- (NSInteger)pageIndexAt:(CGPoint)p {
    for (NSInteger i = 0; i < self.document.pageCount; i++) if (CGRectContainsPoint([self frameOfPage:i], p)) return i;
    return -1;
}

- (void)dropInteraction:(UIDropInteraction *)interaction performDrop:(id<UIDropSession>)session {
    CGPoint at = [session locationInView:_scroll];
    NSInteger page = [self pageIndexAt:at];
    if (page < 0) return;
    CGRect f = [self frameOfPage:page];
    CGFloat k = [self.document sizeOfPage:page].width / f.size.width;
    CGPoint center = CGPointMake((at.x - f.origin.x) * k, (at.y - f.origin.y) * k);
    NSMutableArray *providers = [NSMutableArray new];
    for (UIDragItem *item in session.items) [providers addObject:item.itemProvider];
    __weak XSEditorViewController *weakSelf = self;
    [XSPicturePicker picturesFrom:providers done:^(NSArray<XSPicture *> *pictures) {
        [weakSelf place:pictures onPage:page at:center];
    }];
}

@end
