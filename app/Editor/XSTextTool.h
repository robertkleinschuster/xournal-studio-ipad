// XSTextTool - Text: a tap (Pencil or finger) on an empty place opens a text box there, a tap on a text edits it; the
// keyboard writes. The palette's color, size and font (tapped again) apply to new texts and to the text being edited.
// Tapping elsewhere, closing the keyboard or another tool finishes it: written as an upstream <text> (font size x y
// color), an emptied text is deleted - each one undo step. While a text is edited the page leaves it out (the box shows
// it), and the box stays until the tiles show the result: no flicker.
#import "XSEditorTool.h"

NS_ASSUME_NONNULL_BEGIN

@interface XSTextTool : NSObject <XSEditorTool>
@end

NS_ASSUME_NONNULL_END
