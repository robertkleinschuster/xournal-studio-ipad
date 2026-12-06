// The library's pictures and export: a picture (Photos, Files, clipboard, dropped from another app) becomes a note of
// its own in the folder shown, named after the picture; a note's "Teilen und exportieren …".
#import "XSLibraryViewController+Private.h"

#import "XSDocument.h"
#import "XSEditorViewController.h"
#import "XSExportSheet.h"
#import "XSPicture.h"
#import "XSPicturePicker.h"
#import "XSToast.h"

@implementation XSLibraryViewController (Pictures)

- (UIMenu *)pictureNoteMenu {
    __weak XSLibraryViewController *weakSelf = self;
    UIAction *photos = [UIAction actionWithTitle:@"Aus Fotos" image:[UIImage systemImageNamed:@"photo.on.rectangle"] identifier:nil
                                         handler:^(UIAction *a) { [weakSelf choosePictures:YES]; }];
    UIAction *files = [UIAction actionWithTitle:@"Aus Dateien" image:[UIImage systemImageNamed:@"folder"] identifier:nil
                                        handler:^(UIAction *a) { [weakSelf choosePictures:NO]; }];
    UIDeferredMenuElement *clip = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
        UIAction *paste = [UIAction actionWithTitle:@"Aus Zwischenablage" image:[UIImage systemImageNamed:@"doc.on.clipboard"] identifier:nil
                                            handler:^(UIAction *a) {
            XSLibraryViewController *s = weakSelf;
            NSURL *folder = s.folder;
            [XSPicturePicker picturesFromClipboard:^(NSArray<XSPicture *> *pictures) { [weakSelf makeNotes:pictures in:folder]; }];
        }];
        if (![XSPicturePicker clipboardHasPicture]) paste.attributes = UIMenuElementAttributesDisabled;
        completion(@[paste]);
    }];
    return [UIMenu menuWithTitle:@"Bild als neue Notiz" image:[UIImage systemImageNamed:@"photo"] identifier:nil options:0
                        children:@[photos, files, clip]];
}

- (void)choosePictures:(BOOL)fromPhotos {
    __weak XSLibraryViewController *weakSelf = self;
    NSURL *folder = self.folder;
    self.picturePicker = [[XSPicturePicker alloc] initWithPresenter:self multiple:YES done:^(NSArray<XSPicture *> *pictures) {
        weakSelf.picturePicker = nil;
        [weakSelf makeNotes:pictures in:folder];
    }];
    if (fromPhotos) [self.picturePicker chooseFromPhotos]; else [self.picturePicker chooseFromFiles];
}

- (void)makeNotesFromProviders:(NSArray<NSItemProvider *> *)providers in:(NSURL *)folder {
    __weak XSLibraryViewController *weakSelf = self;
    [XSPicturePicker picturesFrom:providers done:^(NSArray<XSPicture *> *pictures) { [weakSelf makeNotes:pictures in:folder]; }];
}

// One note per picture; a single one is opened.
- (void)makeNotes:(NSArray<XSPicture *> *)pictures in:(NSURL *)folder {
    NSURL *made = nil;
    for (XSPicture *p in pictures) {
        NSURL *url = [XSLibrary.shared freeURLIn:folder name:p.name extension:@"xopp"];
        NSError *error = nil;
        if ([XSDocument createNoteAt:url withPicture:p.data pixelSize:p.pixelSize error:&error]) made = url;
        else [self showError:error];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:XSLibraryDidChange object:nil];
    if (made && pictures.count == 1) [self openURL:made];
    else if (pictures.count > 1) [XSToast show:[NSString stringWithFormat:@"%lu Notizen aus Bildern angelegt", (unsigned long)pictures.count]
                                             in:self.view action:nil handler:nil];
}

- (void)exportItem:(XSItem *)item from:(UIView *)source {
    NSError *error = nil;
    XSDocument *doc = [XSDocument openURL:item.url error:&error];   // only its page count is needed here
    if (!doc) { [self showError:error]; return; }
    UIViewController *sheet = [XSExportSheet sheetForNote:item.url currentPage:-1 pageCount:doc.pageCount];
    sheet.popoverPresentationController.sourceView = source;
    sheet.popoverPresentationController.sourceRect = source.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

@end
