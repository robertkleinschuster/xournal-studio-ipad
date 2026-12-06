// What the library's two files share (the grid, and its actions in +Actions).
#import "XSLibraryViewController.h"

#import "XSItemCell.h"
#import "XSLibrary.h"

typedef NS_ENUM(NSInteger, XSScope) { XSScopeFolder, XSScopeRecents, XSScopeFavorites };

@interface XSLibraryViewController () <UICollectionViewDelegate, UISearchResultsUpdating>
@property (nonatomic) UICollectionView *grid;
@property (nonatomic) UICollectionViewDiffableDataSource<NSString *, NSURL *> *source;
@property (nonatomic) NSDictionary<NSURL *, XSItem *> *items;
@property (nonatomic) XSSort sort;
@property (nonatomic) XSScope scope;
@property (nonatomic, copy) NSString *query;
@property (nonatomic) UIBarButtonItem *syncButton;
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

// the git sync's button, menus and badges live in +Sync
@interface XSLibraryViewController (Sync)
- (UIBarButtonItem *)makeSyncButton;
- (void)updateSyncButton;
- (void)observeSync;
/// "Mit Git verbinden …" for a folder, or "Jetzt synchronisieren" / "Synchronisierung …" for a workspace.
- (NSArray<UIMenuElement *> *)syncMenuElementsFor:(XSItem *)item;
@end
