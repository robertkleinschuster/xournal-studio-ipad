#import "XSMarkupImport.h"

#import "XSDiagnostics.h"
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

// One import at a time, on its own queue: each picks its free names when it starts, so two imports of the same PDF
// never share a name, and a failed one removes only the files it wrote itself. A source the picker copied for the
// app (asCopy, in the app's temporary folder) is removed afterwards.
static dispatch_queue_t ImportQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        q = dispatch_queue_create("markup-import", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    return q;
}

+ (void)importPdf:(NSURL *)source into:(NSURL *)folder done:(void (^)(NSURL *, NSString *, NSError *))done {
    NSString *name = source.URLByDeletingPathExtension.lastPathComponent;
    BOOL scoped = [source startAccessingSecurityScopedResource];
    dispatch_async(ImportQueue(), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        // both files under one free name: the PDF's, and the note's next to it
        NSURL *pdf = [XSLibrary.shared freeURLIn:folder name:name extension:@"pdf"];
        NSURL *note = [pdf.URLByDeletingPathExtension URLByAppendingPathExtension:@"xopp"];
        if ([fm fileExistsAtPath:note.path]) {
            note = [XSLibrary.shared freeURLIn:folder name:name extension:@"xopp"];
            pdf = [note.URLByDeletingPathExtension URLByAppendingPathExtension:@"pdf"];
        }
        NSURL *temp = [fm.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        [fm createDirectoryAtURL:temp withIntermediateDirectories:YES attributes:nil error:nil];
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
            if (import.kept) [parts addObject:[Count(import.kept, @"Anmerkung", @"Anmerkungen") stringByAppendingString:@" im PDF belassen"]];
            summary = parts.count ? [parts componentsJoinedByString:@", "] : @"keine iPad-Anmerkungen gefunden";
        } catch (std::exception const &e) {
            XSLogError([NSString stringWithFormat:@"markup import %@: %s", source.lastPathComponent, e.what()]);
            [fm removeItemAtURL:pdf error:nil];   // nothing half-done stays (both names were free when this began)
            [fm removeItemAtURL:note error:nil];
            error = ImportError(@"die PDF-Datei lässt sich nicht lesen.");
        }
        [fm removeItemAtURL:temp error:nil];
        if (scoped) [source stopAccessingSecurityScopedResource];
        NSString *tmp = fm.temporaryDirectory.URLByStandardizingPath.path;
        if ([source.URLByStandardizingPath.path hasPrefix:[tmp stringByAppendingString:@"/"]]) [fm removeItemAtURL:source error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{ done(error ? nil : note, summary, error); });
    });
}

@end
