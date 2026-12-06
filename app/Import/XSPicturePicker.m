#import "XSPicturePicker.h"

#import "XSPicture.h"

#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface XSPicturePicker () <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@end

@implementation XSPicturePicker {
    __weak UIViewController *_presenter;
    BOOL _multiple;
    XSPicturesHandler _done;
}

- (instancetype)initWithPresenter:(UIViewController *)presenter multiple:(BOOL)multiple done:(XSPicturesHandler)done {
    if ((self = [super init])) {
        _presenter = presenter;
        _multiple = multiple;
        _done = [done copy];
    }
    return self;
}

- (void)chooseFromPhotos {
    PHPickerConfiguration *c = [PHPickerConfiguration new];
    c.filter = [PHPickerFilter imagesFilter];
    c.selectionLimit = _multiple ? 0 : 1;
    c.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:c];
    p.delegate = self;
    [_presenter presentViewController:p animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSMutableArray *providers = [NSMutableArray new];
    for (PHPickerResult *r in results) [providers addObject:r.itemProvider];
    [XSPicturePicker picturesFrom:providers done:_done];
}

- (void)chooseFromFiles {
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage] asCopy:YES];
    p.allowsMultipleSelection = _multiple;
    p.delegate = self;
    [_presenter presentViewController:p animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    XSPicturesHandler done = _done;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray *pictures = [NSMutableArray new];
        for (NSURL *u in urls) {
            @autoreleasepool {
                NSData *data = [NSData dataWithContentsOfURL:u options:NSDataReadingMappedIfSafe error:nil];
                XSPicture *p = data ? [XSPicture pictureWithData:data name:u.lastPathComponent] : nil;
                if (p) [pictures addObject:p];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(pictures); });
    });
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { _done(@[]); }

+ (BOOL)clipboardHasPicture { return UIPasteboard.generalPasteboard.hasImages; }

+ (void)picturesFromClipboard:(XSPicturesHandler)done {
    [self picturesFrom:UIPasteboard.generalPasteboard.itemProviders done:done];
}

+ (void)picturesFrom:(NSArray<NSItemProvider *> *)providers done:(XSPicturesHandler)done {
    dispatch_group_t group = dispatch_group_create();
    NSMutableArray *slots = [NSMutableArray new];   // in the providers' order
    for (NSItemProvider *p in providers) {
        NSMutableArray *slot = [NSMutableArray new];
        [slots addObject:slot];
        if (![p hasItemConformingToTypeIdentifier:UTTypeImage.identifier]) continue;
        NSString *name = p.suggestedName;
        dispatch_group_enter(group);
        [p loadDataRepresentationForTypeIdentifier:UTTypeImage.identifier completionHandler:^(NSData *data, NSError *error) {
            XSPicture *picture = data ? [XSPicture pictureWithData:data name:name] : nil;   // on the loader's thread
            if (picture) [slot addObject:picture];
            dispatch_group_leave(group);
        }];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        NSMutableArray *pictures = [NSMutableArray new];
        for (NSArray *slot in slots) [pictures addObjectsFromArray:slot];
        done(pictures);
    });
}

@end
