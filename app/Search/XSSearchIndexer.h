// XSSearchIndexer - full-text search across the library: the core's SearchIndex kept up to date with the notes on the
// device, stored in Caches (never in the library: not synced, rebuilt when lost).
//
// Work happens only when there is something new, never on a timer:
// - when the search opens (-refresh): notes whose file changed (size, date) are read again, new PDFs' text is
//   extracted (PDFKit), notes that are gone are dropped;
// - when a note is closed (-noteChanged:): that note, if an index exists;
// - after either: pages whose handwriting or pictures are new are recognised (XSHandwriting, XSPictureText: Vision) one
//   at a time at background priority, results stored per key (a page whose writing or pictures did not change is never
//   read again). Paused while the app is in the background, resumed when it returns.
// Searching reads only the index in memory and never waits for any of this; XSSearchIndexDidChange says new results
// may be there.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const XSSearchIndexDidChange;

typedef NS_ENUM(NSInteger, XSHitSource) { XSHitText, XSHitPDF, XSHitHandwriting, XSHitPicture };

@interface XSSearchHit : NSObject
@property (nonatomic, readonly) NSURL *url;
@property (nonatomic, readonly) NSInteger page;
@property (nonatomic, readonly) XSHitSource source;
@property (nonatomic, readonly) NSString *context;
@end

@interface XSSearchIndexer : NSObject
@property (class, nonatomic, readonly) XSSearchIndexer *shared;
- (void)refresh;
- (void)noteChanged:(NSURL *)note;
/// Hits in the notes' texts, PDFs, handwriting and pictures (main thread), and how many pages (handwriting or
/// pictures) still wait for recognition.
- (void)find:(NSString *)query done:(void (^)(NSArray<XSSearchHit *> *hits, NSInteger pending))done;
/// The same in one note only (the open note's search: other notes' hits never use up the limit).
- (void)find:(NSString *)query inNote:(NSURL *)note done:(void (^)(NSArray<XSSearchHit *> *hits, NSInteger pending))done;
@end

NS_ASSUME_NONNULL_END
