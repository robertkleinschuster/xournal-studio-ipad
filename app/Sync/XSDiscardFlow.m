#import "XSDiscardFlow.h"

#import "XSLibrary.h"
#import "XSSyncCenter.h"
#import "XSToast.h"

static const NSUInteger kShown = 8;

static NSString *NameOf(NSString *path) {
    NSString *name = path.lastPathComponent;
    return [name.pathExtension.lowercaseString isEqualToString:@"xopp"] ? name.stringByDeletingPathExtension : name;
}

@implementation XSDiscardFlow

+ (NSString *)list:(NSArray<NSString *> *)files heading:(NSString *)heading {
    if (!files.count) return @"";
    NSMutableString *text = [NSMutableString stringWithFormat:@"%@\n", heading];
    NSArray *sorted = [files sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    for (NSUInteger i = 0; i < sorted.count && i < kShown; i++) [text appendFormat:@"%@\n", NameOf(sorted[i])];
    if (sorted.count > kShown) [text appendFormat:@"… und %lu weitere\n", (unsigned long)(sorted.count - kShown)];
    return text;
}

+ (UIAlertController *)questionFor:(XSDiscardPlan *)plan name:(NSString *)name openNote:(BOOL)openNote
                         confirmed:(void (^)(void))confirmed cancelled:(void (^)(void))cancelled {
    NSMutableArray *parts = [NSMutableArray new];
    NSString *restore = [self list:plan.restore heading:@"Bekommen den Stand der letzten Synchronisierung zurück:"];
    if (restore.length) {
        if (plan.overwritten.count) {
            restore = [restore stringByAppendingString:plan.overwritten.count == 1 ? @"Die jetzige Fassung kommt in den Papierkorb.\n"
                                                                                   : @"Die jetzigen Fassungen kommen in den Papierkorb.\n"];
        }
        [parts addObject:restore];
    }
    NSString *remove = [self list:plan.remove heading:@"Neu seit der letzten Synchronisierung – kommen in den Papierkorb:"];
    if (remove.length) [parts addObject:remove];
    if (openNote) [parts addObject:@"Die offene Notiz wird danach neu geladen.\n"];
    NSString *message = [[parts componentsJoinedByString:@"\n"] stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Änderungen an „%@“ verwerfen?", name]
                                                                 message:message preferredStyle:UIAlertControllerStyleAlert];
    [ask addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        if (cancelled) cancelled();
    }]];
    [ask addAction:[UIAlertAction actionWithTitle:@"Verwerfen" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        confirmed();
    }]];
    return ask;
}

+ (void)discard:(NSURL *)item name:(NSString *)name from:(UIViewController *)controller {
    __weak UIViewController *weakController = controller;
    XSSyncCenter *center = XSSyncCenter.shared;
    [center planDiscard:item completion:^(XSDiscardPlan *plan, NSError *error) {
        UIViewController *c = weakController;
        if (!c) return;
        if (!plan) { [XSToast show:error.localizedDescription in:c.view action:nil handler:nil]; return; }
        if (plan.empty) {
            [XSToast show:[NSString stringWithFormat:@"„%@“ hat keine Änderungen seit der letzten Synchronisierung.", name]
                       in:c.view action:nil handler:nil];
            return;
        }
        if ([center openDocumentIn:plan]) {   // only the editor can take its own note back (it reloads it)
            [XSToast show:@"Eine betroffene Notiz ist gerade geöffnet. Bitte sie zuerst schließen." in:c.view action:nil handler:nil];
            return;
        }
        UIAlertController *ask = [self questionFor:plan name:name openNote:NO confirmed:^{
            [center discard:plan completion:^(id token, NSError *failed) {
                UIViewController *now = weakController;
                if (!now) return;
                if (failed) { [XSToast show:failed.localizedDescription in:now.view action:nil handler:nil]; return; }
                BOOL undoable = ![token isKindOfClass:NSNull.class];
                [XSToast show:[NSString stringWithFormat:@"Änderungen an „%@“ verworfen.", name] in:now.view
                       action:undoable ? @"Widerrufen" : nil handler:undoable ? ^{ [XSLibrary.shared undoTrash:token]; } : nil];
            }];
        } cancelled:nil];
        [c presentViewController:ask animated:YES completion:nil];
    }];
}

@end
