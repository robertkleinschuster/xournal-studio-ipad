// XSSearchResultsViewController - the library's search: notes and folders whose name matches ("Titel"), and pages
// whose typed texts, PDF text or handwriting contain the words ("Im Inhalt", with the passage, the match in bold).
// A hit opens the note at its page. While handwriting is still being read, the footer says how many pages are left;
// results arrive as they are found.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@protocol XSSearchResultsDelegate <NSObject>
/// A name hit (a note, PDF or folder) or a content hit (page >= 0).
- (void)openSearchResult:(NSURL *)url page:(NSInteger)page;
@end

@interface XSSearchResultsViewController : UITableViewController
@property (nonatomic, weak) id<XSSearchResultsDelegate> delegate;
@property (nonatomic, copy) NSString *query;
@end

NS_ASSUME_NONNULL_END
