// XSThumbnails - the first page of notes and PDFs as small pictures for the library: rendered one at a time on a
// background queue (with the same renderer as the editor), kept on disk in Caches/Thumbnails keyed by path, size and
// modification date (a changed file gets a new one), and in memory in an NSCache the system may empty.
#import <UIKit/UIKit.h>

@class XSItem;

NS_ASSUME_NONNULL_BEGIN

@interface XSThumbnails : NSObject
@property (class, nonatomic, readonly) XSThumbnails *shared;
/// The thumbnail if it is at hand; otherwise nil now and `ready` later on the main thread (not called on failure).
- (nullable UIImage *)thumbnailFor:(XSItem *)item ready:(void (^)(UIImage *image))ready;
@end

NS_ASSUME_NONNULL_END
