// XSDocument's pictures: a picture put on a page (import, paste, drag and drop) and a new note made of a picture.
// Pictures are written as upstream writes them: <image> with left/top/right/bottom and the encoded data (base64).
#import "XSDocument+Internal.h"

#include "xournal/io/DocumentFile.h"
#include "xournal/model/XoppFormat.h"
#include "xournal/model/XoppImage.h"

#include <span>

using namespace xournal;

static std::span<std::uint8_t const> Bytes(NSData *data) {
    return {static_cast<std::uint8_t const *>(data.bytes), data.length};
}

@implementation XSDocument (Pictures)

+ (BOOL)createNoteAt:(NSURL *)url withPicture:(NSData *)data pixelSize:(CGSize)pixels error:(NSError **)error {
    if (pixels.width <= 0 || pixels.height <= 0) {
        if (error) *error = [NSError errorWithDomain:@"XournalStudio" code:4
                                            userInfo:@{NSLocalizedDescriptionKey: @"Das Bild lässt sich nicht lesen."}];
        return NO;
    }
    bool landscape = pixels.width > pixels.height;
    double boxW = landscape ? XoppFormat::A4Height : XoppFormat::A4Width, boxH = landscape ? XoppFormat::A4Width : XoppFormat::A4Height;
    double scale = std::min(boxW / pixels.width, boxH / pixels.height);
    double w = pixels.width * scale, h = pixels.height * scale;
    auto doc = XoppDocument::CreateNew();
    auto page = XmlElement::Make(L"page", {{L"width", XoppFormat::FormatShortest(w)}, {L"height", XoppFormat::FormatShortest(h)}});
    page->Append(Background::Solid(L"plain"));
    page->Append(XmlElement::Make(L"layer"));
    auto xopp = XoppPage::FromXml(page);
    xopp->AddToTopLayer({XoppImage::Create({0, 0, w, h}, Bytes(data), (int)pixels.width, (int)pixels.height)});
    doc->Pages() = {xopp};
    try {
        io::DocumentFile::Save(*doc, std::filesystem::path(url.fileSystemRepresentation));
        return YES;
    } catch (std::exception const &e) {
        if (error) *error = [NSError errorWithDomain:@"XournalStudio" code:1
                                            userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithUTF8String:e.what()] ?: @"Fehler"}];
        return NO;
    }
}

- (void)addPicture:(NSData *)data pixelSize:(CGSize)pixels bounds:(CGRect)bounds toPage:(NSInteger)index {
    if (index < 0 || index >= self.pageCount || pixels.width <= 0 || pixels.height <= 0) return;
    auto element = XoppImage::Create({bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height}, Bytes(data),
                                     (int)pixels.width, (int)pixels.height);
    [self.undoManager beginUndoGrouping];
    [self putPictures:{element} onPage:[self idOfPage:index] bounds:bounds];
    [self.undoManager setActionName:@"Bild einfügen"];
    [self.undoManager endUndoGrouping];
}

- (void)putPictures:(std::vector<XmlElementPtr>)images onPage:(uint64_t)pageID bounds:(CGRect)bounds {
    NSInteger index = [self indexOfPageID:pageID];
    if (index == NSNotFound) return;
    _doc->Pages()[(size_t)index]->Images().Add(images);
    __weak XSDocument *weakSelf = self;
    [self.undoManager registerUndoWithTarget:self handler:^(XSDocument *target) {
        [weakSelf takePictures:images fromPage:pageID bounds:bounds];
    }];
    [self pageChanged:index rect:bounds added:NO];
}

- (void)takePictures:(std::vector<XmlElementPtr>)images fromPage:(uint64_t)pageID bounds:(CGRect)bounds {
    NSInteger index = [self indexOfPageID:pageID];
    if (index == NSNotFound) return;
    auto places = _doc->Pages()[(size_t)index]->Images().Remove(images);
    for (auto const &e : images) _pictures.erase(e.get());
    __weak XSDocument *weakSelf = self;
    [self.undoManager registerUndoWithTarget:self handler:^(XSDocument *target) {
        XSDocument *s = weakSelf;
        NSInteger now = [s indexOfPageID:pageID];
        if (now == NSNotFound) return;
        s->_doc->Pages()[(size_t)now]->Images().Restore(places);
        [s pageChanged:now rect:bounds added:NO];
        [s.undoManager registerUndoWithTarget:s handler:^(XSDocument *t) { [t takePictures:images fromPage:pageID bounds:bounds]; }];
    }];
    [self pageChanged:index rect:bounds added:NO];
}

@end
