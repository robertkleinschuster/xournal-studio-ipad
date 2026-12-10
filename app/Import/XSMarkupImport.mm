#import "XSMarkupImport.h"

#import "XSLibrary.h"

#include "xournal/import/PdfMarkupImport.h"
#include "xournal/io/DocumentFile.h"

#include <format>

static NSError *ImportError(NSString *detail) {
    return [NSError errorWithDomain:@"XournalStudio" code:7 userInfo:@{NSLocalizedDescriptionKey:
        [NSString stringWithFormat:@"Import nicht möglich: %@", detail]}];
}

static NSString *Count(NSInteger n, NSString *one, NSString *many) {
    return [NSString stringWithFormat:@"%ld %@", (long)n, n == 1 ? one : many];
}

@implementation XSMarkupImport

+ (void)importPdf:(NSURL *)source into:(NSURL *)folder done:(void (^)(NSURL *, NSString *, NSError *))done {
    NSString *name = source.URLByDeletingPathExtension.lastPathComponent;
    // both files under one free name: the PDF's, and the note's next to it
    NSURL *pdf = [XSLibrary.shared freeURLIn:folder name:name extension:@"pdf"];
    NSURL *note = [pdf.URLByDeletingPathExtension URLByAppendingPathExtension:@"xopp"];
    if ([NSFileManager.defaultManager fileExistsAtPath:note.path]) {
        note = [XSLibrary.shared freeURLIn:folder name:name extension:@"xopp"];
        pdf = [note.URLByDeletingPathExtension URLByAppendingPathExtension:@"pdf"];
    }
    BOOL scoped = [source startAccessingSecurityScopedResource];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSURL *temp = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:temp withIntermediateDirectories:YES attributes:nil error:nil];
        NSError *error = nil;
        NSString *summary = nil;
        try {
            std::filesystem::path tempPath(temp.fileSystemRepresentation);
            auto import = xournal::import::Prepare(std::filesystem::path(source.fileSystemRepresentation),
                std::filesystem::path(pdf.fileSystemRepresentation),
                [&](int round) { return tempPath / std::format("pictures-{}.pdf", round); });
            xournal::import::RenderPictures(import);
            auto doc = xournal::import::CreateDocument(import, std::filesystem::path(pdf.fileSystemRepresentation));
            xournal::io::DocumentFile::Save(*doc, std::filesystem::path(note.fileSystemRepresentation));
            NSMutableArray *parts = [NSMutableArray new];
            if (import.drawings) [parts addObject:Count(import.drawings, @"Handschrift", @"Handschriften")];
            if (import.texts) [parts addObject:Count(import.texts, @"Text", @"Texte")];
            if (import.pictures.size()) [parts addObject:Count((NSInteger)import.pictures.size(), @"Bild", @"Bilder")];
            summary = parts.count ? [parts componentsJoinedByString:@", "] : @"keine iPad-Anmerkungen gefunden";
        } catch (std::exception const &e) {
            NSLog(@"markup import %@: %s", source.lastPathComponent, e.what());
            [NSFileManager.defaultManager removeItemAtURL:pdf error:nil];   // nothing half-done stays
            [NSFileManager.defaultManager removeItemAtURL:note error:nil];
            error = ImportError(@"die PDF-Datei lässt sich nicht lesen.");
        }
        [NSFileManager.defaultManager removeItemAtURL:temp error:nil];
        if (scoped) [source stopAccessingSecurityScopedResource];
        dispatch_async(dispatch_get_main_queue(), ^{ done(error ? nil : note, summary, error); });
    });
}

@end
