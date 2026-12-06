// XSTextRecognition - Vision's text recognition as full-text search uses it, for handwriting (XSHandwriting) and
// pictures (XSPictureText) alike: VNRecognizeTextRequest, accurate, German and English, language correction.
// Synchronous: call it on a background queue (XSSearchIndexer runs one page at a time at background priority).
// Objective-C++ (its callers are).
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The text in the image, one line per recognised line ("" when nothing legible); nil when recognition failed.
NSString *_Nullable XSRecognizeText(CGImageRef image);

NS_ASSUME_NONNULL_END
