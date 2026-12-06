// XSPageNavigator - the open document's pages as thumbnails (XSPageThumbnails: lazy, cached, bounded): tap goes to a
// page; in an editable document a page's menu inserts a page before or after it (blank with the document's ruling,
// with this page's ruling, or a page of the background PDF) or deletes it (undoable, with "Widerrufen"), and pages
// are moved by dragging. The editor shows it as a sidebar (regular width) or a sheet (compact width).
#import <UIKit/UIKit.h>

@class XSDocument, XSPageNavigator;

NS_ASSUME_NONNULL_BEGIN

@protocol XSPageNavigatorDelegate <NSObject>
- (void)navigator:(XSPageNavigator *)navigator goToPage:(NSInteger)index;
- (void)navigatorDidClose:(XSPageNavigator *)navigator;
@end

@interface XSPageNavigator : UIViewController
- (instancetype)initWithDocument:(XSDocument *)document;
@property (nonatomic, weak) id<XSPageNavigatorDelegate> delegate;
/// Inserting, deleting and moving pages (the viewer only goes to pages).
@property (nonatomic) BOOL editable;
/// The page the editor shows (highlighted, kept in sight).
@property (nonatomic) NSInteger currentPage;
@end

NS_ASSUME_NONNULL_END
