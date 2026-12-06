#import "XSPicture.h"

#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

const CGFloat kMaxPicturePixels = 2480;

@interface XSPicture ()
@property (nonatomic, readwrite) NSData *data;
@property (nonatomic, readwrite) CGSize pixelSize;
@property (nonatomic, readwrite) NSString *name;
@end

static NSData *Encode(CGImageRef image, UTType *type) {
    NSMutableData *out = [NSMutableData new];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)out, (__bridge CFStringRef)type.identifier, 1, nil);
    if (!dest) return nil;
    NSDictionary *options = [type isEqual:UTTypeJPEG] ? @{(id)kCGImageDestinationLossyCompressionQuality: @0.85} : @{};
    CGImageDestinationAddImage(dest, image, (__bridge CFDictionaryRef)options);
    BOOL ok = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    return ok ? out : nil;
}

@implementation XSPicture

+ (nullable XSPicture *)pictureWithData:(NSData *)data name:(nullable NSString *)name {
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, nil);
    if (!source) return nil;
    XSPicture *picture = nil;
    NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, nil));
    UTType *type = [UTType typeWithIdentifier:(__bridge NSString *)CGImageSourceGetType(source) ?: @""];
    CGFloat w = [props[(id)kCGImagePropertyPixelWidth] doubleValue], h = [props[(id)kCGImagePropertyPixelHeight] doubleValue];
    NSInteger orientation = props[(id)kCGImagePropertyOrientation] ? [props[(id)kCGImagePropertyOrientation] integerValue] : 1;
    BOOL alpha = [props[(id)kCGImagePropertyHasAlpha] boolValue];
    if (w > 0 && h > 0) {
        picture = [XSPicture new];
        BOOL plain = [type isEqual:UTTypePNG] || [type isEqual:UTTypeJPEG];
        if (plain && orientation == 1 && MAX(w, h) <= kMaxPicturePixels) {
            picture.data = data;
            picture.pixelSize = CGSizeMake(w, h);
        } else {
            NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                                      (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                                      (id)kCGImageSourceThumbnailMaxPixelSize: @(MIN(kMaxPicturePixels, MAX(w, h)))};
            CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
            if (image) {
                BOOL photo = !alpha && ([type conformsToType:UTTypeJPEG] || [type conformsToType:UTTypeHEIC] || [type conformsToType:UTTypeHEIF]);
                picture.data = Encode(image, photo ? UTTypeJPEG : UTTypePNG);
                picture.pixelSize = CGSizeMake(CGImageGetWidth(image), CGImageGetHeight(image));
                CGImageRelease(image);
            }
            if (!picture.data) picture = nil;
        }
    }
    CFRelease(source);
    NSString *base = name.stringByDeletingPathExtension;
    picture.name = base.length ? base : @"Bild";
    return picture;
}

@end
