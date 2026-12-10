#import "XSScanner.h"

#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <VisionKit/VisionKit.h>

static const CGFloat kA4Width = 595.28;      // points
static const CGFloat kMaxPixels = 2480;      // A4 width at 300 dpi
static const CGFloat kJpegQuality = 0.8;

@interface XSScanner () <VNDocumentCameraViewControllerDelegate>
@end

@implementation XSScanner {
    NSURL *_pdf;
    void (^_done)(NSInteger, NSError *);
    XSScanner *_keepAlive;   // the camera's delegate lives while it is shown
}

+ (BOOL)available { return VNDocumentCameraViewController.isSupported; }

+ (void)scanFrom:(UIViewController *)host into:(NSURL *)pdf done:(void (^)(NSInteger, NSError *))done {
    if (!self.available) return;
    XSScanner *s = [XSScanner new];
    s->_pdf = pdf;
    s->_done = [done copy];
    s->_keepAlive = s;
    VNDocumentCameraViewController *camera = [VNDocumentCameraViewController new];
    camera.delegate = s;
    [host presentViewController:camera animated:YES completion:nil];
}

// The scan as JPEG at most kMaxPixels on its long edge, as a CGImage Core Graphics embeds in the PDF as it is (DCT).
static CGImageRef CopyJpeg(UIImage *scan) CF_RETURNS_RETAINED {
    CGImageRef image = scan.CGImage;
    if (!image) return NULL;
    NSMutableData *data = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,
                                                                  (__bridge CFStringRef)UTTypeJPEG.identifier, 1, NULL);
    if (!dest) return NULL;
    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    CGImageRef scaled = NULL;
    if (MAX(w, h) > kMaxPixels) {
        CGFloat f = kMaxPixels / MAX(w, h);
        size_t sw = (size_t)lround(w * f), sh = (size_t)lround(h * f);
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL, sw, sh, 8, 0, rgb, (uint32_t)kCGImageAlphaNoneSkipLast);
        CGColorSpaceRelease(rgb);
        if (ctx) {
            CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
            CGContextDrawImage(ctx, CGRectMake(0, 0, sw, sh), image);
            scaled = CGBitmapContextCreateImage(ctx);
            CGContextRelease(ctx);
        }
    }
    CGImageDestinationAddImage(dest, scaled ?: image, (__bridge CFDictionaryRef)@{(id)kCGImageDestinationLossyCompressionQuality: @(kJpegQuality)});
    BOOL ok = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    if (scaled) CGImageRelease(scaled);
    if (!ok) return NULL;
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
    CGImageRef jpeg = CGImageCreateWithJPEGDataProvider(provider, NULL, true, kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    return jpeg;
}

static BOOL WritePdf(VNDocumentCameraScan *scan, NSURL *url) {
    CGContextRef pdf = CGPDFContextCreateWithURL((__bridge CFURLRef)url, NULL,
                                                 (__bridge CFDictionaryRef)@{(id)kCGPDFContextCreator: @"Xournal Studio"});
    if (!pdf) return NO;
    BOOL ok = YES;
    for (NSUInteger i = 0; i < scan.pageCount && ok; i++) {
        @autoreleasepool {
            CGImageRef jpeg = CopyJpeg([scan imageOfPageAtIndex:i]);
            if (!jpeg) { ok = NO; break; }
            CGFloat w = CGImageGetWidth(jpeg), h = CGImageGetHeight(jpeg);
            CGRect box = CGRectMake(0, 0, kA4Width, round(kA4Width * h / w * 100) / 100);
            CGContextBeginPage(pdf, &box);
            CGContextDrawImage(pdf, box, jpeg);
            CGContextEndPage(pdf);
            CGImageRelease(jpeg);
        }
    }
    CGPDFContextClose(pdf);
    CGContextRelease(pdf);
    if (!ok) [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    return ok;
}

- (void)finish:(VNDocumentCameraViewController *)camera then:(void (^)(void))then {
    [camera dismissViewControllerAnimated:YES completion:then];
    _keepAlive = nil;
}

- (void)documentCameraViewController:(VNDocumentCameraViewController *)camera didFinishWithScan:(VNDocumentCameraScan *)scan {
    NSURL *url = _pdf;
    void (^done)(NSInteger, NSError *) = _done;
    [self finish:camera then:^{
        if (!scan.pageCount) return;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            BOOL ok = WritePdf(scan, url);
            dispatch_async(dispatch_get_main_queue(), ^{
                done(ok ? (NSInteger)scan.pageCount : 0, ok ? nil : [NSError errorWithDomain:@"XSScanner" code:1 userInfo:
                    @{NSLocalizedDescriptionKey: @"Der Scan konnte nicht gesichert werden."}]);
            });
        });
    }];
}

- (void)documentCameraViewControllerDidCancel:(VNDocumentCameraViewController *)camera {
    [self finish:camera then:nil];
}

- (void)documentCameraViewController:(VNDocumentCameraViewController *)camera didFailWithError:(NSError *)error {
    void (^done)(NSInteger, NSError *) = _done;
    [self finish:camera then:^{ done(0, error); }];
}

@end
