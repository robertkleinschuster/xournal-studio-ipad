#import "XSEditorViewController+Sync.h"
#import "XSEditorViewController+Private.h"

#import "XSDocument.h"
#import "XSLibrary.h"
#import "XSSyncCenter.h"
#import "XSToast.h"

@implementation XSEditorViewController (Sync)

- (void)documentPulled:(NSNotification *)notification {
    if (!self.view.window || self.presentedViewController) return;   // not on screen: XSSyncCenter decides
    ((NSMutableDictionary *)notification.userInfo)[XSSyncHandledKey] = @YES;
    [self finishTool];   // a text being written or a drag in progress counts as a change of this note
    XSDocument *doc = self.document;
    if (!doc.hasUnsavedChanges) {   // everything was saved before the sync: the pulled file is simply newer
        [self reopenWithMessage:@"Auf einem anderen Gerät geändert – neu geladen."];
        return;
    }
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:@"Auf einem anderen Gerät geändert"
        message:@"Die Synchronisierung hat diese Notiz geändert, während du weitergeschrieben hast."
        preferredStyle:UIAlertControllerStyleAlert];
    __weak XSEditorViewController *weakSelf = self;
    UIAlertAction *copy = [UIAlertAction actionWithTitle:@"Meine als Kopie speichern" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf saveMineAsCopy];
    }];
    [ask addAction:copy];
    [ask addAction:[UIAlertAction actionWithTitle:@"Neu laden (meine verwerfen)" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [weakSelf reopenWithMessage:@"Neu geladen: die Version vom anderen Gerät."];
    }]];
    [ask addAction:[UIAlertAction actionWithTitle:@"Meine behalten" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        XSEditorViewController *s = weakSelf;
        [s.document releaseSyncHold];
        [XSToast show:@"Eigene Version behalten: sie ersetzt beim Speichern die geholte; die bleibt in der Git-Historie."
                   in:s.view action:nil handler:nil];
    }]];
    ask.preferredAction = copy;
    [self presentViewController:ask animated:YES completion:nil];
}

- (void)saveMineAsCopy {
    XSDocument *doc = self.document;
    NSURL *folder = doc.url.URLByDeletingLastPathComponent;
    NSString *name = [NSString stringWithFormat:@"%@ (Kopie von %@)", doc.url.URLByDeletingPathExtension.lastPathComponent,
                      XSSyncCenter.shared.machineName];
    NSURL *copy = [XSLibrary.shared freeURLIn:folder name:name extension:@"xopp"];
    NSError *error = nil;
    if (![doc writeCopyTo:copy error:&error]) {
        [doc releaseSyncHold];   // nothing lost: the user's version stays and is saved over the pulled one
        [XSToast show:[NSString stringWithFormat:@"Keine Kopie gespeichert (%@): deine Version ersetzt beim Speichern die geholte.",
                       error.localizedDescription] in:self.view action:nil handler:nil];
        return;
    }
    [self reopenWithMessage:[NSString stringWithFormat:@"Deine Version liegt als „%@“ daneben.",
                             copy.URLByDeletingPathExtension.lastPathComponent]];
}

// The note again from its file, in this editor's place.
- (void)reopenWithMessage:(NSString *)message {
    XSDocument *old = self.document;
    [old abandonChangesForSync];
    UINavigationController *nav = self.navigationController;
    NSError *error = nil;
    XSDocument *fresh = [NSFileManager.defaultManager fileExistsAtPath:old.url.path] ? [XSDocument openURL:old.url error:&error] : nil;
    if (!fresh) {
        [nav popViewControllerAnimated:YES];
        [XSToast show:error ? error.localizedDescription : @"Die Notiz wurde auf einem anderen Gerät gelöscht oder umbenannt."
                   in:nav.view action:nil handler:nil];
        return;
    }
    NSMutableArray *controllers = [nav.viewControllers mutableCopy];
    NSUInteger index = [controllers indexOfObject:self];
    if (index == NSNotFound) return;
    controllers[index] = [[XSEditorViewController alloc] initWithDocument:fresh];
    [nav setViewControllers:controllers animated:NO];
    [XSToast show:message in:nav.view action:nil handler:nil];
}

@end
