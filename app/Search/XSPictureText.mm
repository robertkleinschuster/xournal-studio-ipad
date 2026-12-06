#import "XSPictureText.h"

#import "XSTextRecognition.h"

#include "xournal/model/XoppImage.h"

#import <ImageIO/ImageIO.h>

// The long edge pictures are read at: the app's own limit for pictures it writes (A4 width at 300 dpi, XSPicture) -
// larger ones are decoded smaller (a 2480 px RGBA bitmap is 24 MB at most, one at a time).
static const int kMaxPixels = 2480;

@implementation XSPictureText

+ (CGImageRef)copyImageOf:(xournal::XmlElement const &)element CF_RETURNS_RETAINED {
    auto data = xournal::XoppImage::GetData(element);
    if (data.empty() || xournal::XoppImage::IsPdf(data)) return nullptr;
    CFDataRef cf = CFDataCreate(nullptr, data.data(), static_cast<CFIndex>(data.size()));
    CGImageSourceRef source = CGImageSourceCreateWithData(cf, nullptr);
    CFRelease(cf);
    if (!source) return nullptr;
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(kMaxPixels),
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @NO,
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES,
    };
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    return image;
}

+ (nullable NSString *)textOfPage:(xournal::XoppPage const &)page {
    NSMutableArray<NSString *> *texts = [NSMutableArray new];
    for (auto const &element : page.Images().List()) {
        if (element->Name() != L"image") continue;
        @autoreleasepool {
            CGImageRef image = [self copyImageOf:*element];
            if (!image) continue;   // not a picture that can be shown: nothing to read either
            NSString *text = XSRecognizeText(image);
            CGImageRelease(image);
            if (!text) return nil;
            if (text.length) [texts addObject:text];
        }
    }
    return [texts componentsJoinedByString:@"\n"];
}

@end
