// XSDocument's C++ side, for the editor's tools and the renderer (Objective-C++ only). Every change is undoable (one
// step each) and autosaved; the core's PageEditor does the work (core/model/PageEditor.h).
#import "XSDocument.h"

#include "XSRenderList.h"

#include "xournal/model/Ink.h"
#include "xournal/model/PageEditor.h"
#include "xournal/model/XoppText.h"

#include <optional>
#include <vector>

@interface XSDocument (Core)

/// What the page draws now (main thread; cached until the page changes). Hidden parts (a lifted selection, the text
/// being edited) are left out.
- (xs::PageRenderPtr)renderOfPage:(NSInteger)index;
/// Forgets the cached render list (a page drawn once, as the export does: memory stays one page's).
- (void)releaseRenderOfPage:(NSInteger)index;
/// Only what the selection draws (no paper): the lifted selection's picture.
- (xs::PageRenderPtr)renderOfSelection:(xournal::Selection const &)selection onPage:(NSInteger)index;

- (void)addFilledContour:(std::vector<xournal::Point> const &)points color:(xournal::Color)color onPage:(NSInteger)index;

/// Adds a stroke on top of the page (undoable): its id; nothing for one that draws nothing.
- (std::optional<xournal::StrokeId>)addStroke:(xournal::StrokeInk const &)ink toPage:(NSInteger)index;
/// The drawn lines of the page's strokes that reach within `radius` of `a` or `b` (page units; core
/// StrokeSnap::Neighbours): what a new stroke's ends snap to.
- (std::vector<std::vector<xournal::Point>>)linesNear:(xournal::Point)a or:(xournal::Point)b radius:(double)radius
                                               onPage:(NSInteger)index;
/// Adds a stroke as drawn and replaces it - with the strokes it joins (consecutive strokes recognized as one shape,
/// core ShapeQueue) - by its recognized shape: two undo steps, so the first undo brings the stroke and the joined ones
/// back as they were ("Formerkennung"), the second takes the stroke away. The shape's stroke; nothing when the shape
/// was not written (a joined stroke is gone; the stroke stays as drawn) or nothing was added.
- (std::optional<xournal::StrokeId>)addStroke:(xournal::StrokeInk const &)ink recognizedAs:(xournal::StrokeInk const &)shape
                                      joining:(std::vector<xournal::StrokeId> const &)joined toPage:(NSInteger)index;

/// The eraser along `centers` (page units, one input event's way): exact or whole strokes, a circle or (`square`) a
/// square of side 2 x radius, recorded in `drag`; a drag is one undo step (-endErasing:onPage:).
- (void)eraseAlong:(std::vector<xournal::Point> const &)centers radius:(double)radius wholeStrokes:(BOOL)whole
            square:(BOOL)square onPage:(NSInteger)index drag:(xournal::EraseDrag &)drag;
- (void)endErasing:(xournal::EraseDrag const &)drag onPage:(NSInteger)index;
/// Takes a drag's erasing back without an undo step (the touch was not meant to erase).
- (void)revertErasing:(xournal::EraseDrag const &)drag onPage:(NSInteger)index;

/// The lasso's selection (Xournal++'s rule: wholly inside) and its area (page units).
- (xournal::Selection)selectInLasso:(std::vector<xournal::Point> const &)lasso onPage:(NSInteger)index;
/// The topmost stroke, text or picture under a point (a tap with the lasso).
- (xournal::Selection)selectAt:(xournal::Point)point radius:(double)radius onPage:(NSInteger)index;
- (xournal::Rect)boundsOfSelection:(xournal::Selection const &)selection onPage:(NSInteger)index;
- (std::optional<xournal::LineFrame>)lineOfSelection:(xournal::Selection const &)selection onPage:(NSInteger)index;
/// Moves/scales the selection (undoable).
- (void)transformSelection:(xournal::Selection const &)selection by:(xournal::Matrix const &)m onPage:(NSInteger)index;
/// Moves the selection between pages, in source-to-target page coordinates, as one undo step.
- (xournal::Selection)transferSelection:(xournal::Selection const &)selection fromPage:(NSInteger)source
                                toPage:(NSInteger)target by:(xournal::Matrix const &)m;
/// The selection's strokes in another color (undoable, "Farbe ändern"; core PageEditor::Recolor), in place - the
/// selection stays the same strokes. NO: nothing changed.
- (BOOL)recolorSelection:(xournal::Selection const &)selection to:(xournal::Color)color onPage:(NSInteger)index;
/// Deletes the selection (undoable).
- (void)removeSelection:(xournal::Selection const &)selection onPage:(NSInteger)index name:(NSString *)name;
/// The selection as the app's clipboard data (an XoppClip as XML).
- (NSData *)clipOfSelection:(xournal::Selection const &)selection onPage:(NSInteger)index;
/// Pastes clipboard data centered at `center` (page units, kept on the page; undoable): what was pasted.
- (xournal::Selection)pasteClip:(NSData *)clip centeredAt:(xournal::Point)center onPage:(NSInteger)index;

/// Hides a selection or text from the page's tiles while it is lifted or edited (not a change of the document).
- (void)hide:(xournal::Selection const &)selection onPage:(NSInteger)index;
- (void)unhidePage:(NSInteger)index;

/// The text at a point (its measured area contains it), topmost first; null: none.
- (xournal::XmlElementPtr)textAt:(xournal::Point)point onPage:(NSInteger)index;
/// A new text (undoable); empty content adds nothing.
- (xournal::XmlElementPtr)addText:(xournal::TextEdit const &)edit onPage:(NSInteger)index;
/// Changes a text (undoable); empty content deletes it.
- (void)applyText:(xournal::TextEdit const &)edit to:(xournal::XmlElementPtr const &)text onPage:(NSInteger)index;

@end
