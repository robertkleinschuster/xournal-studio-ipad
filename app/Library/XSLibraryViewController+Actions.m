#import "XSLibraryViewController+Private.h"

#import "XSDiagnostics.h"

#import "XSDocument.h"
#import "XSFolderPicker.h"
#import "XSMarkupImport.h"
#import "XSScanner.h"
#import "XSToast.h"

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static UTType *XoppType(void) {
    return [UTType typeWithIdentifier:@"com.github.xournalpp.xopp"] ?: [UTType typeWithFilenameExtension:@"xopp"];
}

@implementation XSLibraryViewController (Actions)

#pragma mark - Menus

- (UIMenu *)addMenu {
    __weak XSLibraryViewController *weakSelf = self;
    return [UIMenu menuWithChildren:@[
        [UIAction actionWithTitle:@"Neue Notiz" image:[UIImage systemImageNamed:@"square.and.pencil"] identifier:nil handler:^(UIAction *a) {
            XSLibraryViewController *s = weakSelf;
            NSError *error = nil;
            NSURL *u = [XSLibrary.shared newNoteIn:s.folder error:&error];
            if (u) [s openURL:u]; else [s showError:error];
        }],
        [UIAction actionWithTitle:@"Neuer Ordner" image:[UIImage systemImageNamed:@"folder.badge.plus"] identifier:nil handler:^(UIAction *a) {
            XSLibraryViewController *s = weakSelf;
            NSError *error = nil;
            NSURL *u = [XSLibrary.shared newFolderIn:s.folder error:&error];
            if (!u) { [s showError:error]; return; }
            [s reload];
            XSItem *item = [XSLibrary.shared itemAt:u];
            if (item) [s rename:item];   // named right away, in place
        }],
        [UIAction actionWithTitle:@"PDF oder Notiz importieren…" image:[UIImage systemImageNamed:@"square.and.arrow.down"] identifier:nil handler:^(UIAction *a) {
            [weakSelf importFromFiles];
        }],
        [UIAction actionWithTitle:@"PDF mit iPad-Anmerkungen importieren…" image:[UIImage systemImageNamed:@"pencil.tip.crop.circle.badge.arrow.forward"]
                       identifier:nil handler:^(UIAction *a) { [weakSelf importMarkupFromFiles]; }],
        [self pictureNoteMenu],
        [self scanAction],
        [UIAction actionWithTitle:@"Ordner öffnen …" image:[UIImage systemImageNamed:@"externaldrive.badge.plus"] identifier:nil
                          handler:^(UIAction *a) { [weakSelf openFolderFromFiles]; }],
    ]];
}

// "Dokument scannen": the scan becomes a PDF in this folder and opens as a new note for it (docs/pdf.md).
- (UIMenuElement *)scanAction {
    __weak XSLibraryViewController *weakSelf = self;
    UIAction *scan = [UIAction actionWithTitle:@"Dokument scannen" image:[UIImage systemImageNamed:@"doc.viewfinder"] identifier:nil
                                       handler:^(UIAction *a) {
        XSLibraryViewController *s = weakSelf;
        NSURL *pdf = [XSLibrary.shared freeURLIn:s.folder name:[@"Scan " stringByAppendingString:XSDocument.defaultName]
                                       extension:@"pdf"];
        [XSScanner scanFrom:s into:pdf done:^(NSInteger pages, NSError *error) {
            XSLibraryViewController *t = weakSelf;
            if (!pages) { [t showError:error]; return; }
            [t reload];
            [t openURL:pdf];   // a PDF opens as a new note named after it, next to it
        }];
    }];
    if (!XSScanner.available) scan.attributes = UIMenuElementAttributesDisabled;
    return scan;
}

- (UIMenu *)sortMenu {
    __weak XSLibraryViewController *weakSelf = self;
    UIAction *(^option)(NSString *, XSSort) = ^UIAction *(NSString *title, XSSort sort) {
        UIAction *a = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *x) {
            weakSelf.sort = sort;
            [NSUserDefaults.standardUserDefaults setInteger:sort forKey:@"sort"];
            [weakSelf reload];
        }];
        a.state = self.sort == sort ? UIMenuElementStateOn : UIMenuElementStateOff;
        return a;
    };
    UIDeferredMenuElement *dynamic = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
        completion(@[option(@"Name", XSSortName), option(@"Datum", XSSortDate)]);
    }];
    UIAction *log = [UIAction actionWithTitle:@"Fehlerprotokoll teilen …" image:[UIImage systemImageNamed:@"doc.text.magnifyingglass"]
                                   identifier:nil handler:^(UIAction *a) { [weakSelf shareDiagnostics]; }];
    UIMenu *help = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[log]];
    return [UIMenu menuWithTitle:@"Sortieren nach" children:@[dynamic, help]];
}

// The device's error log and iOS's crash reports (XSDiagnostics), shared where the user chooses (mail, AirDrop, Files).
- (void)shareDiagnostics {
    UIViewController *share = [XSDiagnostics shareSheetFrom:self.navigationItem.rightBarButtonItems.lastObject];
    if (!share) {
        [XSToast show:@"Noch nichts protokolliert." in:self.view action:nil handler:nil];
        return;
    }
    [self presentViewController:share animated:YES completion:nil];
}

- (UIContextMenuConfiguration *)menuFor:(XSItem *)item {
    __weak XSLibraryViewController *weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil
        actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        if (item.location) {   // an opened folder: only taken out of the library again (its git sync stays available)
            UIAction *remove = [UIAction actionWithTitle:@"Aus der Bibliothek entfernen" image:[UIImage systemImageNamed:@"minus.circle"]
                                              identifier:nil handler:^(UIAction *a) {
                if (![weakSelf refuseWhileSyncing:@[item.url]]) [XSLibrary.shared removeLocation:item.url];
            }];
            remove.subtitle = @"Der Ordner und seine Dateien bleiben, wo sie sind";
            NSMutableArray *groups = [NSMutableArray array];
            NSArray *sync = [weakSelf syncMenuElementsFor:item];
            if (sync.count) [groups addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:sync]];
            [groups addObject:remove];
            return [UIMenu menuWithChildren:groups];
        }
        BOOL favorite = [XSLibrary.shared isFavorite:item];
        UIAction *rename = [UIAction actionWithTitle:@"Umbenennen" image:[UIImage systemImageNamed:@"pencil"] identifier:nil
                                             handler:^(UIAction *a) { [weakSelf rename:item]; }];
        UIAction *duplicate = [UIAction actionWithTitle:@"Duplizieren" image:[UIImage systemImageNamed:@"plus.square.on.square"] identifier:nil
                                                handler:^(UIAction *a) {
            NSError *error = nil;
            if (![XSLibrary.shared duplicate:item error:&error]) [weakSelf showError:error];
        }];
        UIAction *move = [UIAction actionWithTitle:@"Verschieben nach…" image:[UIImage systemImageNamed:@"folder"] identifier:nil
                                           handler:^(UIAction *a) { [weakSelf moveItems:@[item]]; }];
        UIAction *star = [UIAction actionWithTitle:favorite ? @"Kein Favorit mehr" : @"Favorit"
                                             image:[UIImage systemImageNamed:favorite ? @"star.slash" : @"star"] identifier:nil
                                           handler:^(UIAction *a) { [XSLibrary.shared setFavorite:!favorite item:item]; }];
        UIAction *trash = [UIAction actionWithTitle:@"Löschen" image:[UIImage systemImageNamed:@"trash"] identifier:nil
                                            handler:^(UIAction *a) { [weakSelf trashItems:@[item]]; }];
        trash.attributes = UIMenuElementAttributesDestructive;
        NSMutableArray *first = [NSMutableArray arrayWithObjects:rename, duplicate, move, star, nil];
        if (item.kind == XSItemNote && UIApplication.sharedApplication.supportsMultipleScenes) {
            [first addObject:[UIAction actionWithTitle:@"In neuem Fenster öffnen" image:[UIImage systemImageNamed:@"rectangle.split.2x1"]
                                            identifier:nil handler:^(UIAction *a) { [weakSelf openInNewWindow:item.url]; }]];
        }
        if (item.kind == XSItemNote) {
            [first addObject:[UIAction actionWithTitle:@"Teilen und exportieren …" image:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                            identifier:nil handler:^(UIAction *a) {
                XSLibraryViewController *s = weakSelf;
                NSIndexPath *ip = [s.source indexPathForItemIdentifier:item.url];
                [s exportItem:item from:ip ? [s.grid cellForItemAtIndexPath:ip] : s.view];
            }]];
        }
        NSMutableArray *groups = [NSMutableArray arrayWithObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil
            options:UIMenuOptionsDisplayInline children:first]];
        NSArray *sync = [weakSelf syncMenuElementsFor:item];
        if (sync.count) [groups addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:sync]];
        [groups addObject:trash];
        return [UIMenu menuWithChildren:groups];
    }];
}

#pragma mark - Actions

- (void)rename:(XSItem *)item {
    NSIndexPath *ip = [self.source indexPathForItemIdentifier:item.url];
    if (!ip) return;
    [self.grid scrollToItemAtIndexPath:ip atScrollPosition:UICollectionViewScrollPositionCenteredVertically animated:NO];
    [self.grid layoutIfNeeded];
    XSItemCell *cell = (XSItemCell *)[self.grid cellForItemAtIndexPath:ip];
    __weak XSLibraryViewController *weakSelf = self;
    [cell beginRenaming:^(NSString *name) {
        if (!name || [name isEqualToString:item.name]) return;
        if ([weakSelf refuseWhileSyncing:@[item.url]]) return;
        NSError *error = nil;
        if (![XSLibrary.shared rename:item to:name error:&error]) [weakSelf showError:error];
    }];
}

- (void)moveItems:(NSArray<XSItem *> *)items {
    if (!items.count) return;
    __weak XSLibraryViewController *weakSelf = self;
    NSString *title = items.count == 1 ? [NSString stringWithFormat:@"„%@“ verschieben nach", items.firstObject.name]
                                       : [NSString stringWithFormat:@"%lu Objekte verschieben nach", (unsigned long)items.count];
    [self presentViewController:[XSFolderPicker sheetWithTitle:title action:@"Verschieben" chosen:^(NSURL *folder) {
        if ([weakSelf refuseWhileSyncing:[[items valueForKey:@"url"] arrayByAddingObject:folder]]) return;
        NSError *error = nil;
        NSArray *moved = [XSLibrary.shared move:items to:folder error:&error];
        if (error) [weakSelf showError:error];
        else if (moved.count) [XSToast show:[NSString stringWithFormat:@"Nach „%@“ verschoben", folder.lastPathComponent]
                                         in:weakSelf.view action:nil handler:nil];
        if (weakSelf.grid.editing) [weakSelf toggleSelecting];
    }] animated:YES completion:nil];
}

- (void)trashItems:(NSArray<XSItem *> *)items {
    if (!items.count || [self refuseWhileSyncing:[items valueForKey:@"url"]]) return;
    NSError *error = nil;
    id token = [XSLibrary.shared trash:items error:&error];
    if (!token) { [self showError:error]; return; }
    NSString *text = items.count == 1 ? [NSString stringWithFormat:@"„%@“ gelöscht", items.firstObject.name]
                                      : [NSString stringWithFormat:@"%lu Objekte gelöscht", (unsigned long)items.count];
    [XSToast show:text in:self.view action:@"Widerrufen" handler:^{ [XSLibrary.shared undoTrash:token]; }];
}

// The in-app import button: the system's picker only to reach outside the library (another app's files); the copy
// lands in the folder shown.
// "Ordner öffnen …": any folder the Files app reaches becomes a place of the library (XSLibrary addLocation:).
- (void)openFolderFromFiles {
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFolder]];
    p.allowsMultipleSelection = NO;
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)importFromFiles {
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypePDF, XoppType()] asCopy:YES];
    p.allowsMultipleSelection = YES;
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

// "PDF mit iPad-Anmerkungen importieren" (XSMarkupImport, docs/ipad-markup.md): the markup becomes the note's strokes,
// texts and pictures, on the PDF without it.
- (void)importMarkupFromFiles {
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypePDF] asCopy:YES];
    p.allowsMultipleSelection = NO;
    p.delegate = self;
    self.markupPicker = p;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)importMarkup:(NSURL *)source {
    __weak XSLibraryViewController *weakSelf = self;
    [XSToast show:[NSString stringWithFormat:@"„%@“ wird importiert …", source.URLByDeletingPathExtension.lastPathComponent]
               in:self.view action:nil handler:nil];
    [XSMarkupImport importPdf:source into:self.folder done:^(NSURL *note, NSString *summary, NSError *error) {
        XSLibraryViewController *s = weakSelf;
        if (!s) return;
        if (!note) { [s showError:error]; return; }
        [s reload];
        [XSToast show:[NSString stringWithFormat:@"Importiert: %@", summary] in:s.view action:nil handler:nil];
        [s openURL:note];
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (controller == self.markupPicker) {
        if (urls.firstObject) [self importMarkup:urls.firstObject];
        return;
    }
    NSNumber *dir = nil;
    if (urls.count == 1 && [urls.firstObject getResourceValue:&dir forKey:NSURLIsDirectoryKey error:nil] && dir.boolValue) {
        NSError *error = nil;
        if (![XSLibrary.shared addLocation:urls.firstObject error:&error]) { [self showError:error]; return; }
        [self reload];
        [self.navigationController pushViewController:[[XSLibraryViewController alloc] initWithFolder:urls.firstObject] animated:YES];
        return;
    }
    NSURL *open = nil;
    for (NSURL *u in urls) {
        NSError *error = nil;
        NSURL *copied = [XSLibrary.shared import:u into:self.folder error:&error];
        if (!copied) [self showError:error];
        else if (!open) open = copied;
    }
    if (open && urls.count == 1) [self openURL:open];
}

#pragma mark - Drag and drop

- (void)setupDragAndDrop {
    self.grid.dragDelegate = self;
    self.grid.dropDelegate = self;
    self.grid.dragInteractionEnabled = YES;
}

- (NSArray<UIDragItem *> *)collectionView:(UICollectionView *)cv itemsForBeginningDragSession:(id<UIDragSession>)session atIndexPath:(NSIndexPath *)ip {
    XSItem *item = self.items[[self.source itemIdentifierForIndexPath:ip]];
    if (!item) return @[];
    NSItemProvider *provider = item.kind == XSItemFolder ? [NSItemProvider new] : [[NSItemProvider alloc] initWithContentsOfURL:item.url];
    // a note dragged to the screen's edge opens in a window of its own
    if (item.kind == XSItemNote) [provider registerObject:[XSLibraryViewController activityForNote:item.url page:-1]
                                               visibility:NSItemProviderRepresentationVisibilityOwnProcess];
    UIDragItem *drag = [[UIDragItem alloc] initWithItemProvider:provider];
    drag.localObject = item;   // inside the app: a move; to another app: the file
    return @[drag];
}

- (UICollectionViewDropProposal *)collectionView:(UICollectionView *)cv dropSessionDidUpdate:(id<UIDropSession>)session
                                withDestinationIndexPath:(NSIndexPath *)ip {
    XSItem *target = ip ? self.items[[self.source itemIdentifierForIndexPath:ip]] : nil;
    BOOL local = session.localDragSession != nil;
    if (local) {
        if (target.kind != XSItemFolder) return [[UICollectionViewDropProposal alloc] initWithDropOperation:UIDropOperationForbidden];
        return [[UICollectionViewDropProposal alloc] initWithDropOperation:UIDropOperationMove intent:UICollectionViewDropIntentInsertIntoDestinationIndexPath];
    }
    BOOL files = [session hasItemsConformingToTypeIdentifiers:@[UTTypePDF.identifier, XoppType().identifier, UTTypeImage.identifier]];
    return [[UICollectionViewDropProposal alloc] initWithDropOperation:files ? UIDropOperationCopy : UIDropOperationForbidden
        intent:target.kind == XSItemFolder ? UICollectionViewDropIntentInsertIntoDestinationIndexPath : UICollectionViewDropIntentUnspecified];
}

- (void)collectionView:(UICollectionView *)cv performDropWithCoordinator:(id<UICollectionViewDropCoordinator>)coordinator {
    NSIndexPath *ip = coordinator.destinationIndexPath;
    XSItem *target = ip ? self.items[[self.source itemIdentifierForIndexPath:ip]] : nil;
    NSURL *folder = target.kind == XSItemFolder ? target.url : self.folder;
    NSMutableArray<XSItem *> *local = [NSMutableArray new];
    NSMutableArray<NSItemProvider *> *pictures = [NSMutableArray new];
    for (id<UICollectionViewDropItem> d in coordinator.items) {
        if ([d.dragItem.localObject isKindOfClass:XSItem.class]) { [local addObject:d.dragItem.localObject]; continue; }
        NSItemProvider *p = d.dragItem.itemProvider;
        if (![p hasItemConformingToTypeIdentifier:UTTypePDF.identifier] && ![p hasItemConformingToTypeIdentifier:XoppType().identifier]) {
            [pictures addObject:p];   // a picture becomes a note of its own
            continue;
        }
        NSString *type = [p hasItemConformingToTypeIdentifier:UTTypePDF.identifier] ? UTTypePDF.identifier : XoppType().identifier;
        __weak XSLibraryViewController *weakSelf = self;
        [p loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *error) {
            // the file exists only during this call: copied into the library before it returns
            NSError *e = error;
            NSURL *copied = url ? [XSLibrary.shared import:url into:folder error:&e] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{ if (!copied) [weakSelf showError:e]; });
        }];
    }
    if (pictures.count) [self makeNotesFromProviders:pictures in:folder];
    if (local.count && target.kind == XSItemFolder && ![self refuseWhileSyncing:[[local valueForKey:@"url"] arrayByAddingObject:folder]]) {
        NSError *error = nil;
        [XSLibrary.shared move:local to:folder error:&error];
        if (error) [self showError:error];
    }
}

@end
