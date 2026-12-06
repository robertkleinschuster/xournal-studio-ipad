// The editor's part in the git sync: when a sync changed the open note, it is opened again from the file - or, when
// it was written in meanwhile, the user chooses, as in the Windows app's SyncController::ResolvePulledDocument.
#import "XSEditorViewController.h"

@interface XSEditorViewController (Sync)
/// XSSyncDidPullOpenDocument for this editor's note.
- (void)documentPulled:(NSNotification *)notification;
@end
