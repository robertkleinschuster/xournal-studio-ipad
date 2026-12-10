// XSNoteSearch - "In Notiz suchen" (Cmd+F): every place a text stands in the open note, as the Windows app's search
// pane: its typed texts and its PDF's text with where they are on the page (marked when a hit is chosen), its
// handwriting and the text in its pictures (from the library's index, XSSearchIndexer: the page only). Case,
// diacritics and width are ignored, as in the library's search. docs/documents.md
#import <UIKit/UIKit.h>

#import "XSSearchIndexer.h"

@class XSDocument, XSNoteSearchViewController;

NS_ASSUME_NONNULL_BEGIN

@interface XSNoteHit : NSObject
@property (nonatomic, readonly) NSInteger page;            // the note's page (0-based)
@property (nonatomic, readonly) XSHitSource source;
@property (nonatomic, readonly) NSString *context;         // the match with text around it
@property (nonatomic, readonly) NSArray<NSValue *> *rects; // where on the page (page units); empty: the page only
@end

@protocol XSNoteSearchDelegate <NSObject>
- (void)noteSearch:(XSNoteSearchViewController *)search chose:(XSNoteHit *)hit;
@end

/// The search field and the hits, page by page.
@interface XSNoteSearchViewController : UITableViewController
- (instancetype)initWithDocument:(XSDocument *)document;
@property (nonatomic, weak) id<XSNoteSearchDelegate> delegate;
/// The hits for a query (main thread for the typed texts, the PDF read on a queue of its own); `done` on the main
/// thread, hits in page order.
+ (void)find:(NSString *)query in:(XSDocument *)document done:(void (^)(NSArray<XSNoteHit *> *hits))done;
@end

NS_ASSUME_NONNULL_END
