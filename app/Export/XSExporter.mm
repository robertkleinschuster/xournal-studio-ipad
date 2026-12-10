#import "XSExporter.h"

#import "XSDocument+Core.h"
#include "XSPageRenderer.h"

#include "xournal/import/IpadExport.h"
#include "xournal/io/DocumentFile.h"
#include "xournal/pdf/DocumentExport.h"
#include "xournal/model/PortableCopy.h"

static NSURL *ExportRoot(void) {
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    return [caches URLByAppendingPathComponent:@"Export" isDirectory:YES];
}

static NSError *Failure(NSString *detail) {
    return [NSError errorWithDomain:@"XournalStudio" code:5 userInfo:@{NSLocalizedDescriptionKey:
        [NSString stringWithFormat:@"Export nicht möglich: %@", detail]}];
}

static dispatch_queue_t ExportQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        q = dispatch_queue_create("export", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    return q;
}

@implementation XSExporter

+ (void)removeOldExports {
    dispatch_async(ExportQueue(), ^{ [NSFileManager.defaultManager removeItemAtURL:ExportRoot() error:nil]; });
}

+ (void)exportNote:(NSURL *)note format:(XSExportFormat)format pages:(NSIndexSet *)pages
              done:(void (^)(NSArray<NSURL *> *, NSError *))done {
    dispatch_async(ExportQueue(), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm removeItemAtURL:ExportRoot() error:nil];
        NSURL *folder = [ExportRoot() URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        NSError *error = nil;
        NSArray *files = nil;
        if ([fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:&error]) {
            NSString *name = note.URLByDeletingPathExtension.lastPathComponent;
            NSURL *pdf = [folder URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"pdf"]];
            files = format == XSExportPDF ? [self pdfOf:note pages:pages to:pdf error:&error]
                  : format == XSExportIpad ? [self ipadPdfOf:note to:pdf error:&error]
                                           : [self copyOf:note to:folder error:&error];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(files, files ? nil : error); });
    });
}

// One page at a time: its render list is built, drawn into the PDF context and released.
+ (NSArray<NSURL *> *)pdfOf:(NSURL *)note pages:(NSIndexSet *)pages to:(NSURL *)target error:(NSError **)error {
    XSDocument *doc = [XSDocument openURL:note error:error];
    if (!doc) return nil;
    NSIndexSet *chosen = pages ?: [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, (NSUInteger)doc.pageCount)];
    NSDictionary *info = @{(id)kCGPDFContextTitle: note.URLByDeletingPathExtension.lastPathComponent,
                           (id)kCGPDFContextCreator: @"Xournal Studio"};
    CGContextRef ctx = CGPDFContextCreateWithURL((__bridge CFURLRef)target, nullptr, (__bridge CFDictionaryRef)info);
    if (!ctx) {
        if (error) *error = Failure(@"die PDF-Datei lässt sich nicht anlegen.");
        return nil;
    }
    CGPDFDocumentRef pdf = doc.pdf;
    __block NSUInteger written = 0;
    [chosen enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if ((NSInteger)i >= doc.pageCount) { *stop = YES; return; }
        @autoreleasepool {
            xs::PageRenderPtr page = [doc renderOfPage:(NSInteger)i];
            CGRect box = CGRectMake(0, 0, page->width, page->height);
            NSData *mediaBox = [NSData dataWithBytes:&box length:sizeof box];
            CGPDFContextBeginPage(ctx, (__bridge CFDictionaryRef)@{(id)kCGPDFContextMediaBox: mediaBox});
            CGContextTranslateCTM(ctx, 0, page->height);   // the renderer draws in page units, y down
            CGContextScaleCTM(ctx, 1, -1);
            xs::DrawPage(ctx, *page, pdf, box);
            CGPDFContextEndPage(ctx);
            [doc releaseRenderOfPage:(NSInteger)i];
            written++;
        }
    }];
    CGPDFContextClose(ctx);
    CGContextRelease(ctx);
    if (!written) {
        if (error) *error = Failure(@"keine Seite gewählt.");
        return nil;
    }
    return @[target];
}

// "Für iPad": the note as saved, every page (core IpadExport; the pages drawn by XSPdfPages).
+ (NSArray<NSURL *> *)ipadPdfOf:(NSURL *)note to:(NSURL *)target error:(NSError **)error {
    try {
        auto doc = xournal::io::DocumentFile::Load(std::filesystem::path(note.fileSystemRepresentation));
        xournal::pdf::ExportOptions options;
        options.producer = "Xournal Studio for iPad";
        xournal::import::ExportForIpad(xournal::pdf::PrepareExport(*doc), std::filesystem::path(target.fileSystemRepresentation), options);
        return @[target];
    } catch (std::exception const &e) {
        NSLog(@"ipad export %@: %s", note.lastPathComponent, e.what());
        if (error) *error = Failure([NSString stringWithUTF8String:e.what()] ?: @"");
        return nil;
    }
}

+ (void)ipadOmissionsOf:(NSURL *)note done:(void (^)(NSInteger))done {
    dispatch_async(ExportQueue(), ^{
        NSInteger omitted = 0;
        try {
            auto doc = xournal::io::DocumentFile::Load(std::filesystem::path(note.fileSystemRepresentation));
            omitted = xournal::import::OmittedByIpadExport(xournal::pdf::PrepareExport(*doc)).Total();
        } catch (std::exception const &e) {
            NSLog(@"ipad export %@: %s", note.lastPathComponent, e.what());   // the export itself says what fails
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(omitted); });
    });
}

// The note as saved, with its attachments copied next to it and referred to by name.
+ (NSArray<NSURL *> *)copyOf:(NSURL *)note to:(NSURL *)folder error:(NSError **)error {
    try {
        auto doc = xournal::io::DocumentFile::Load(std::filesystem::path(note.fileSystemRepresentation));
        auto copies = xournal::MakePortable(*doc, std::filesystem::path(folder.fileSystemRepresentation));
        NSMutableArray *files = [NSMutableArray new];
        NSURL *target = [folder URLByAppendingPathComponent:note.lastPathComponent];
        [files addObject:target];
        for (auto const &c : copies) {
            NSURL *from = [NSURL fileURLWithPath:[NSString stringWithUTF8String:c.source.c_str()]];
            NSURL *to = [NSURL fileURLWithPath:[NSString stringWithUTF8String:c.copy.c_str()]];
            if (![NSFileManager.defaultManager copyItemAtURL:from toURL:to error:error]) return nil;
            [files addObject:to];
        }
        xournal::io::DocumentFile::Save(*doc, std::filesystem::path(target.fileSystemRepresentation));
        return files;
    } catch (std::exception const &e) {
        if (error) *error = Failure([NSString stringWithUTF8String:e.what()] ?: @"");
        return nil;
    }
}

@end
