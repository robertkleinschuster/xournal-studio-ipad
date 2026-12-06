// XSPicturePicker - where pictures come from: Photos (PHPicker: no access to the photo library is asked for, only the
// chosen photos reach the app), Files (the system's picker, only to reach outside the app), the clipboard, and drag
// and drop (item providers). Decoding runs off the main thread; the pictures arrive on the main thread.
#import <UIKit/UIKit.h>

@class XSPicture;

NS_ASSUME_NONNULL_BEGIN

typedef void (^XSPicturesHandler)(NSArray<XSPicture *> *pictures);

@interface XSPicturePicker : NSObject
/// The picker for one choice; keep it until `done` ran.
- (instancetype)initWithPresenter:(UIViewController *)presenter multiple:(BOOL)multiple done:(XSPicturesHandler)done;
- (void)chooseFromPhotos;
- (void)chooseFromFiles;
/// Whether the clipboard holds a picture (without reading it: no paste prompt).
+ (BOOL)clipboardHasPicture;
/// The clipboard's pictures.
+ (void)picturesFromClipboard:(XSPicturesHandler)done;
/// Pictures of item providers (a drop, the photo picker's results); those that are no picture are left out.
+ (void)picturesFrom:(NSArray<NSItemProvider *> *)providers done:(XSPicturesHandler)done;
@end

NS_ASSUME_NONNULL_END
