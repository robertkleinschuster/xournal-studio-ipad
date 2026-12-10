// The editor's part in the git sync: when a sync changed the open note, it is opened again from the file - or, when
// it was written in meanwhile, the user chooses, as in the Windows app's SyncController::ResolvePulledDocument. And
// "Änderungen verwerfen" of the open note: back to the state of the last sync, reloaded (XSDiscardFlow).
#import "XSEditorViewController.h"

@interface XSEditorViewController (Sync)
/// XSSyncDidPullOpenDocument for this editor's note.
- (void)documentPulled:(NSNotification *)notification;
/// XSDocumentChangedOutside: another app or device wrote the note while it is open.
- (void)documentChangedOutside;
/// The bar's "Mehr" menu item: "Änderungen verwerfen …" while the note lies in a synchronised folder.
- (UIMenuElement *)discardMenuElement;
@end
