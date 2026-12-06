// XSDocument's C++ side, for the editor and the renderer (Objective-C++ only).
#import "XSDocument.h"

#include "XSRenderList.h"

#include "xournal/model/Ink.h"

#include <vector>

@interface XSDocument (Core)

/// What the page draws now (main thread; cached until the page changes).
- (xs::PageRenderPtr)renderOfPage:(NSInteger)index;
/// Forgets the cached render list (a page drawn once, as the export does: memory stays one page's).
- (void)releaseRenderOfPage:(NSInteger)index;
/// Adds a stroke on top of the page (undoable); NO for one that draws nothing.
- (BOOL)addStroke:(xournal::StrokeInk const &)ink toPage:(NSInteger)index;
/// Strokes within radius of a point (page units), top first.
- (std::vector<xournal::StrokeId>)strokesNear:(xournal::Point)point radius:(double)radius onPage:(NSInteger)index;
/// Removes strokes (undoable, one step).
- (void)eraseStrokes:(std::vector<xournal::StrokeId> const &)ids onPage:(NSInteger)index;

@end
