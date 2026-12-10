#import "XSEditorViewController+Sync.h"
#import "XSEditorViewController+Private.h"

#import "XSDiscardFlow.h"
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

// The same three answers as for a pull, for a note in a folder of the Files app (iCloud Drive, another app) that was
// written elsewhere while open (review 2026-12-10: the autosave silently replaced the other version).
- (void)documentChangedOutside {
    if (!self.view.window || self.presentedViewController) return;
    [self finishTool];
    XSDocument *doc = self.document;
    if (!doc.hasUnsavedChanges) {
        [self reopenWithMessage:@"Anderswo geändert – neu geladen."];
        return;
    }
    [doc holdSaves];   // no save over the other version while asking (released by the answer)
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:@"Anderswo geändert"
        message:@"Eine andere App oder ein anderes Gerät hat diese Notiz geändert, während du geschrieben hast."
        preferredStyle:UIAlertControllerStyleAlert];
    __weak XSEditorViewController *weakSelf = self;
    UIAlertAction *copy = [UIAlertAction actionWithTitle:@"Meine als Kopie speichern" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf saveMineAsCopy];
    }];
    [ask addAction:copy];
    [ask addAction:[UIAlertAction actionWithTitle:@"Neu laden (meine verwerfen)" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [weakSelf reopenWithMessage:@"Neu geladen: die andere Version."];
    }]];
    [ask addAction:[UIAlertAction actionWithTitle:@"Meine behalten" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        XSEditorViewController *s = weakSelf;
        [s.document releaseSyncHold];
        [XSToast show:@"Eigene Version behalten: sie ersetzt beim Speichern die andere." in:s.view action:nil handler:nil];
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

#pragma mark - Discarding the note's changes

- (UIMenuElement *)discardMenuElement {
    __weak XSEditorViewController *weakSelf = self;
    return [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
        XSEditorViewController *s = weakSelf;
        BOOL synced = s && [XSSyncCenter.shared workspaceOf:s.document.url] != nil;
        UIAction *a = [UIAction actionWithTitle:@"Änderungen verwerfen …" image:[UIImage systemImageNamed:@"arrow.uturn.backward.circle"]
                                     identifier:nil handler:^(UIAction *x) { [weakSelf discardChanges]; }];
        if (synced) a.attributes = UIMenuElementAttributesDestructive;
        else {
            a.attributes = UIMenuElementAttributesDisabled;
            a.subtitle = @"Nur in einem synchronisierten Ordner";
        }
        completion(@[a]);
    }];
}

// As the Windows app: the note's state of the last sync (commit) comes back; what it is now goes to the trash as a
// copy; the note is opened again. While asking, the note is saved and held (no save, no sync writes in between).
- (void)discardChanges {
    [self finishTool];
    XSDocument *doc = self.document;
    __weak XSEditorViewController *weakSelf = self;
    [doc holdForSync:^{
        [XSSyncCenter.shared planDiscard:doc.url completion:^(XSDiscardPlan *plan, NSError *error) {
            XSEditorViewController *s = weakSelf;
            if (!s || !plan || plan.empty) {
                [doc releaseSyncHold];
                if (s) [XSToast show:plan ? @"Diese Notiz hat keine Änderungen seit dem letzten Commit."
                                         : error.localizedDescription in:s.view action:nil handler:nil];
                return;
            }
            UIAlertController *ask = [XSDiscardFlow questionFor:plan name:s.title openNote:YES confirmed:^{
                [XSSyncCenter.shared discard:plan completion:^(id token, NSError *failed) {
                    XSEditorViewController *now = weakSelf;
                    if (failed || !now) {
                        [doc releaseSyncHold];   // nothing changed: the note stays as it is
                        if (now) [XSToast show:failed.localizedDescription in:now.view action:nil handler:nil];
                        return;
                    }
                    BOOL isNew = [plan.remove containsObject:doc.url.URLByStandardizingPath.path];
                    NSString *text = isNew ? @"Verworfen: die neue Notiz liegt im Papierkorb."
                                           : @"Verworfen: Stand des letzten Commits (alte Fassung im Papierkorb).";
                    [now reopenWithMessage:text ifGone:text];
                }];
            } cancelled:^{ [doc releaseSyncHold]; }];
            [s presentViewController:ask animated:YES completion:nil];
        }];
    }];
}

// The note again from its file, in this editor's place.
- (void)reopenWithMessage:(NSString *)message {
    [self reopenWithMessage:message ifGone:@"Die Notiz wurde auf einem anderen Gerät gelöscht oder umbenannt."];
}

// `gone`: said when the file is not there any more (the editor closes).
- (void)reopenWithMessage:(NSString *)message ifGone:(NSString *)gone {
    XSDocument *old = self.document;
    [old abandonChangesForSync];
    [old stopWatchingFile];
    UINavigationController *nav = self.navigationController;
    NSError *error = nil;
    XSDocument *fresh = [NSFileManager.defaultManager fileExistsAtPath:old.url.path] ? [XSDocument openURL:old.url error:&error] : nil;
    if (!fresh) {
        [nav popViewControllerAnimated:YES];
        [XSToast show:error ? error.localizedDescription : gone in:nav.view action:nil handler:nil];
        return;
    }
    NSMutableArray *controllers = [nav.viewControllers mutableCopy];
    NSUInteger index = [controllers indexOfObject:self];
    if (index == NSNotFound) return;
    controllers[index] = [[XSEditorViewController alloc] initWithDocument:fresh page:self.currentPage editing:_compactEditing];
    [nav setViewControllers:controllers animated:NO];
    [XSToast show:message in:nav.view action:nil handler:nil];
}

@end
