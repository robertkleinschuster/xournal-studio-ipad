// XSFolderWatcher - learns when another process (the Files app, a sync) changes the library folder: an NSFilePresenter
// on it, so the system tells us - no polling. Notifications within a short time are joined into one call.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface XSFolderWatcher : NSObject
- (instancetype)initWithFolder:(NSURL *)folder changed:(void (^)(void))changed;
@end

NS_ASSUME_NONNULL_END
