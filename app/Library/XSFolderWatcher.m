#import "XSFolderWatcher.h"

@interface XSFolderWatcher () <NSFilePresenter>
@end

@implementation XSFolderWatcher {
    NSURL *_folder;
    void (^_changed)(void);
    NSOperationQueue *_queue;
    BOOL _pending;
}

- (instancetype)initWithFolder:(NSURL *)folder changed:(void (^)(void))changed {
    if ((self = [super init])) {
        _folder = folder;
        _changed = [changed copy];
        _queue = [NSOperationQueue new];
        _queue.maxConcurrentOperationCount = 1;
        [NSFileCoordinator addFilePresenter:self];
    }
    return self;
}

- (void)dealloc { [NSFileCoordinator removeFilePresenter:self]; }

- (NSURL *)presentedItemURL { return _folder; }
- (NSOperationQueue *)presentedItemOperationQueue { return _queue; }

// joined: a sync touching a hundred files reloads the library once
- (void)notify {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_pending) return;
        self->_pending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            self->_pending = NO;
            self->_changed();
        });
    });
}

- (void)presentedSubitemDidChangeAtURL:(NSURL *)url { [self notify]; }
- (void)presentedSubitemDidAppearAtURL:(NSURL *)url { [self notify]; }
- (void)presentedSubitemAtURL:(NSURL *)oldURL didMoveToURL:(NSURL *)newURL { [self notify]; }
- (void)accommodatePresentedSubitemDeletionAtURL:(NSURL *)url completionHandler:(void (^)(NSError *))completionHandler {
    completionHandler(nil);
    [self notify];
}
- (void)presentedItemDidChange { [self notify]; }

@end
