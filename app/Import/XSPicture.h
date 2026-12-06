// XSPicture - a picture from outside (Photos, Files, the clipboard, drag and drop), made ready for a note: the encoded
// data written into the <image> element and its size in pixels.
//
// What is written (decided from the source, never guessed from its content):
// - PNG and JPEG data that is upright (no EXIF turn: Xournal++ draws the data as it is) and at most kMaxPixels on its
//   long edge is written unchanged - no quality lost, no time spent;
// - everything else (HEIC from the camera, turned photos, larger pictures, other formats) is decoded once at most
//   kMaxPixels (the width of an A4 page at 300 dpi: more is never visible on a page or in print) with its turn applied,
//   and written as JPEG when the source is a photograph format without transparency (JPEG, HEIC/HEIF), otherwise as
//   PNG. Xournal++ (1.2 and later), the Windows app and this app read both.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

extern const CGFloat kMaxPicturePixels;

@interface XSPicture : NSObject
@property (nonatomic, readonly) NSData *data;
@property (nonatomic, readonly) CGSize pixelSize;
/// A name for a note made of it (the file's or the photo's name without extension; "Bild" when it has none).
@property (nonatomic, readonly) NSString *name;
/// Decodes (and if needed re-encodes) encoded picture data; nil when it is not a picture.
+ (nullable XSPicture *)pictureWithData:(NSData *)data name:(nullable NSString *)name;
@end

NS_ASSUME_NONNULL_END
