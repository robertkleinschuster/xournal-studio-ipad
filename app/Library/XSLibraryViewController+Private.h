// What the library's two files share (the grid, and its actions in +Actions).
#import "XSLibraryViewController.h"

#import "XSItemCell.h"
#import "XSLibrary.h"

typedef NS_ENUM(NSInteger, XSScope) { XSScopeFolder, XSScopeRecents, XSScopeFavorites };

@class XSPicturePicker;

@interface XSLibraryViewController () <UICollectionViewDelegate, UISearchResultsUpdating>
@property (nonatomic) UICollectionView *grid;
@property (nonatomic) UICollectionViewDiffableDataSource<NSString *, NSURL *> *source;
@property (nonatomic) NSDictionary<NSURL *, XSItem *> *items;
@property (nonatomic) XSSort sort;
@property (nonatomic) XSScope scope;
@property (nonatomic, copy) NSString *query;
@property (nonatomic) UIBarButtonItem *syncButton;
@property (nonatomic) XSPicturePicker *picturePicker;   // while pictures are chosen (+Pictures)
@property (nonatomic, weak) UIDocumentPickerViewController *markupPicker;   // "PDF mit iPad-Anmerkungen importieren"
- (void)reload;
- (void)showError:(NSError *)error;
- (NSArray<XSItem *> *)selectedItems;
- (void)toggleSelecting;
@end

// drag and drop and the import picker live in +Actions
@interface XSLibraryViewController (Actions) <UICollectionViewDragDelegate, UICollectionViewDropDelegate, UIDocumentPickerDelegate>
- (UIMenu *)addMenu;
- (UIMenu *)sortMenu;
- (UIContextMenuConfiguration *)menuFor:(XSItem *)item;
- (void)rename:(XSItem *)item;
- (void)moveItems:(NSArray<XSItem *> *)items;
- (void)trashItems:(NSArray<XSItem *> *)items;
- (void)importFromFiles;
- (void)setupDragAndDrop;
@end

// pictures as new notes and exporting a note live in +Pictures
@interface XSLibraryViewController (Pictures)
/// "Bild als Notiz" (Photos, Files, clipboard) for the folder shown.
- (UIMenu *)pictureNoteMenu;
/// Pictures dropped from another app become notes in `folder`.
- (void)makeNotesFromProviders:(NSArray<NSItemProvider *> *)providers in:(NSURL *)folder;
/// "Teilen und exportieren …" for a note of the grid.
- (void)exportItem:(XSItem *)item from:(UIView *)source;
@end

// the git sync's button, menus and badges live in +Sync
@interface XSLibraryViewController (Sync)
- (UIBarButtonItem *)makeSyncButton;
- (void)updateSyncButton;
- (void)observeSync;
/// "Mit Git verbinden …" for a folder, or "Jetzt synchronisieren" / "Synchronisierung …" for a workspace.
- (NSArray<UIMenuElement *> *)syncMenuElementsFor:(XSItem *)item;
/// YES (and says so) when one of the places is in, or holds, a workspace git is working in right now: renaming,
/// moving, deleting or removing it then would pull the folder from under git (libgit2 writes on into the old path).
- (BOOL)refuseWhileSyncing:(NSArray<NSURL *> *)places;
@end
