// XSInputPolicy - whether a finger writes or scrolls (palm rejection, "Mit dem Finger zeichnen"), decided by rules,
// never guessed from a touch's size:
//
//  - The user's own choice ("Mit dem Finger zeichnen" in the palette) wins, once made; it is remembered.
//  - Until then (automatic): fingers scroll and zoom as soon as an Apple Pencil has written on this device (remembered:
//    the iPad with a Pencil) or when the system's "Nur mit Apple Pencil zeichnen" is on (UIPencilInteraction
//    .prefersPencilOnlyDrawing); otherwise one finger writes (an iPad without a Pencil, the iPhone).
//
// When a finger writes, two fingers scroll and zoom: a second finger takes the first one's stroke back. When the Pencil
// touches while a finger writes, the finger was the palm: its stroke is taken back too (XSEditorViewController+Input).
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, XSFingerDrawing) { XSFingerDrawingAutomatic, XSFingerDrawingOn, XSFingerDrawingOff };

@interface XSInputPolicy : NSObject

@property (class, nonatomic, readonly) XSInputPolicy *shared;

/// The user's choice (automatic until the switch is used).
@property (nonatomic) XSFingerDrawing fingerDrawing;
/// An Apple Pencil has written on this device (set by the editor at the first Pencil touch; remembered).
@property (nonatomic, readonly) BOOL pencilSeen;
- (void)notePencil;

/// Whether one finger writes (the rules above).
@property (nonatomic, readonly) BOOL fingerWrites;

@end

NS_ASSUME_NONNULL_END
