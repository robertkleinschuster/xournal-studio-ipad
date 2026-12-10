#import "XSLibrary.h"

#import "XSDocument.h"
#import "XSFolderWatcher.h"

NSNotificationName const XSLibraryDidChange = @"XSLibraryDidChange";
NSNotificationName const XSLibraryItemMoved = @"XSLibraryItemMoved";
NSString *const XSMovedFrom = @"from";
NSString *const XSMovedTo = @"to";

static NSString *const kRecents = @"recents", *const kFavorites = @"favorites";
static NSString *const kLastPages = @"lastPages";           // note (as recents name it) -> page
static const NSUInteger kMaxLastPages = 300;
static NSString *const kLocations = @"library.locations";   // the opened folders' bookmarks
static const NSUInteger kMaxRecents = 30;

@interface XSItem ()
@property (nonatomic, readwrite) NSURL *url;
@property (nonatomic, readwrite) XSItemKind kind;
@property (nonatomic, readwrite) NSString *name, *relativePath;
@property (nonatomic, readwrite) NSDate *modified;
@property (nonatomic, readwrite) unsigned long long size;
@property (nonatomic, readwrite) BOOL location;
@end
@implementation XSItem
- (BOOL)isEqual:(id)other { return [other isKindOfClass:XSItem.class] && [((XSItem *)other).url isEqual:_url]; }
- (NSUInteger)hash { return _url.hash; }
@end

@interface XSTrashToken : NSObject
@property (nonatomic) NSArray<NSArray *> *moves; // [trash place, original place (, @YES: a copy that replaces it)]
@end
@implementation XSTrashToken
@end

static NSError *Fail(NSString *text) {
    return [NSError errorWithDomain:@"XournalStudio" code:3 userInfo:@{NSLocalizedDescriptionKey: text}];
}

@implementation XSLibrary {
    NSFileManager *_fm;
    NSURL *_trash;
    XSFolderWatcher *_watcher;
    NSMutableArray<NSURL *> *_opened;             // opened folders, access started (kept for the app's life)
    NSMutableArray<XSFolderWatcher *> *_watchers; // theirs
}

+ (XSLibrary *)shared {
    static XSLibrary *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [XSLibrary new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _fm = [NSFileManager new];
        _root = [[_fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject URLByStandardizingPath];
        NSURL *support = [_fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
        _trash = [support URLByAppendingPathComponent:@"Papierkorb" isDirectory:YES];
        [_fm createDirectoryAtURL:_trash withIntermediateDirectories:YES attributes:nil error:nil];
        _watcher = [[XSFolderWatcher alloc] initWithFolder:_root changed:^{
            [[NSNotificationCenter defaultCenter] postNotificationName:XSLibraryDidChange object:nil];
        }];
        [self openLocations];
    }
    return self;
}

#pragma mark - Opened folders

static NSString *PathOfURL(NSURL *u) { return u.URLByStandardizingPath.URLByResolvingSymlinksInPath.path; }

static BOOL AtOrBelow(NSString *path, NSString *root) {
    return [path isEqualToString:root] || [path hasPrefix:[root stringByAppendingString:@"/"]];
}

// The bookmarks resolved and their access started; a stale one is written again, one that no longer resolves is kept
// (the place may come back: an external drive, a provider signed out) but not shown.
- (void)openLocations {
    _opened = [NSMutableArray array];
    _watchers = [NSMutableArray array];
    NSMutableArray *kept = [NSMutableArray array];
    for (NSData *bookmark in [NSUserDefaults.standardUserDefaults arrayForKey:kLocations]) {
        if (![bookmark isKindOfClass:NSData.class]) continue;
        BOOL stale = NO;
        NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark options:NSURLBookmarkResolutionWithoutUI relativeToURL:nil
                                   bookmarkDataIsStale:&stale error:nil];
        NSData *keep = bookmark;
        if (url && [url startAccessingSecurityScopedResource]) {
            if (stale) keep = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:nil] ?: bookmark;
            [self watch:url];
        }
        [kept addObject:keep];
    }
    [NSUserDefaults.standardUserDefaults setObject:kept forKey:kLocations];
}

- (void)watch:(NSURL *)url {
    [_opened addObject:url.URLByStandardizingPath];
    [_watchers addObject:[[XSFolderWatcher alloc] initWithFolder:url changed:^{
        [[NSNotificationCenter defaultCenter] postNotificationName:XSLibraryDidChange object:nil];
    }]];
}

- (NSArray<NSURL *> *)locations {
    return [_opened sortedArrayUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        return [a.lastPathComponent localizedStandardCompare:b.lastPathComponent];
    }];
}

- (NSArray<NSURL *> *)roots { return [@[_root] arrayByAddingObjectsFromArray:self.locations]; }

- (NSURL *)rootOf:(NSURL *)url {
    NSString *path = PathOfURL(url);
    for (NSURL *r in _opened) if (AtOrBelow(path, PathOfURL(r))) return r;
    return AtOrBelow(path, PathOfURL(_root)) ? _root : nil;
}

- (BOOL)addLocation:(NSURL *)folder error:(NSError **)error {
    BOOL access = [folder startAccessingSecurityScopedResource];
    NSString *path = PathOfURL(folder);
    for (NSURL *r in self.roots) {
        if (AtOrBelow(path, PathOfURL(r)) || AtOrBelow(PathOfURL(r), path)) {
            if (access) [folder stopAccessingSecurityScopedResource];
            if (error) *error = Fail(r == _root ? @"Dieser Ordner ist schon in der Bibliothek."
                                                : [NSString stringWithFormat:@"„%@“ ist schon geöffnet.", r.lastPathComponent]);
            return NO;
        }
    }
    NSError *e = nil;
    NSData *bookmark = [folder bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:&e];
    if (!bookmark || !access) {
        if (access) [folder stopAccessingSecurityScopedResource];
        if (error) *error = Fail([NSString stringWithFormat:@"Der Ordner lässt sich nicht öffnen%@",
                                  e.localizedDescription ? [@": " stringByAppendingString:e.localizedDescription] : @"."]);
        return NO;
    }
    NSMutableArray *list = [[NSUserDefaults.standardUserDefaults arrayForKey:kLocations] ?: @[] mutableCopy];
    [list addObject:bookmark];
    [NSUserDefaults.standardUserDefaults setObject:list forKey:kLocations];
    [self watch:folder];
    [self changed];
    return YES;
}

- (void)removeLocation:(NSURL *)folder {
    NSString *path = PathOfURL(folder);
    NSMutableArray *list = [NSMutableArray array];
    for (NSData *bookmark in [NSUserDefaults.standardUserDefaults arrayForKey:kLocations]) {
        BOOL stale = NO;
        NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark options:NSURLBookmarkResolutionWithoutUI relativeToURL:nil
                                   bookmarkDataIsStale:&stale error:nil];
        if (url && [PathOfURL(url) isEqualToString:path]) continue;
        [list addObject:bookmark];
    }
    [NSUserDefaults.standardUserDefaults setObject:list forKey:kLocations];
    for (NSUInteger i = 0; i < _opened.count; i++) {
        if (![PathOfURL(_opened[i]) isEqualToString:path]) continue;
        [_opened[i] stopAccessingSecurityScopedResource];
        [_opened removeObjectAtIndex:i];
        [_watchers removeObjectAtIndex:i];
        break;
    }
    // recents and favorites inside it go too
    for (NSString *key in @[kRecents, kFavorites]) {
        [self update:key with:^NSArray *(NSArray<NSString *> *l) {
            return [l filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *p, id b) {
                return !AtOrBelow(p, path);
            }]];
        }];
    }
    [self changed];
}

// always on the main thread: an import from a drop runs on a loader's thread
- (void)changed {
    dispatch_block_t post = ^{ [[NSNotificationCenter defaultCenter] postNotificationName:XSLibraryDidChange object:self]; };
    if (NSThread.isMainThread) post(); else dispatch_async(dispatch_get_main_queue(), post);
}

// Paths kept in the settings: relative to the library's root (its container moves with app updates), absolute ("/...")
// in an opened folder.
- (NSString *)relative:(NSURL *)url {
    NSString *root = _root.path, *path = url.URLByStandardizingPath.path;
    if (!AtOrBelow(path, root)) return path;
    path = [path substringFromIndex:root.length];
    while ([path hasPrefix:@"/"]) path = [path substringFromIndex:1];
    return path;
}

- (NSURL *)absolute:(NSString *)relative {
    return [relative hasPrefix:@"/"] ? [NSURL fileURLWithPath:relative] : [_root URLByAppendingPathComponent:relative];
}

#pragma mark - Listing

- (nullable XSItem *)itemAt:(NSURL *)url {
    NSDictionary *a = [_fm attributesOfItemAtPath:url.path error:nil];
    if (!a) return nil;
    XSItem *i = [XSItem new];
    i.url = url.URLByStandardizingPath;
    i.relativePath = [self relative:url];
    i.modified = a.fileModificationDate ?: [NSDate distantPast];
    i.size = a.fileSize;
    NSString *ext = url.pathExtension.lowercaseString;
    i.kind = [a.fileType isEqualToString:NSFileTypeDirectory] ? XSItemFolder
           : [ext isEqualToString:@"xopp"] ? XSItemNote : [ext isEqualToString:@"pdf"] ? XSItemPDF : XSItemOther;
    i.name = i.kind == XSItemNote ? url.URLByDeletingPathExtension.lastPathComponent : url.lastPathComponent;
    return i;
}

- (NSArray<XSItem *> *)sorted:(NSArray<XSItem *> *)items sort:(XSSort)sort {
    return [items sortedArrayUsingComparator:^NSComparisonResult(XSItem *a, XSItem *b) {
        if ((a.kind == XSItemFolder) != (b.kind == XSItemFolder)) return a.kind == XSItemFolder ? NSOrderedAscending : NSOrderedDescending;
        if (sort == XSSortDate) {
            NSComparisonResult r = [b.modified compare:a.modified];
            if (r != NSOrderedSame) return r;
        }
        return [a.name localizedStandardCompare:b.name];   // as Finder and File Explorer: "2" before "10"
    }];
}

- (NSArray<XSItem *> *)itemsIn:(NSURL *)folder sort:(XSSort)sort {
    NSMutableArray *items = [NSMutableArray new];
    for (NSURL *u in [_fm contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil
                                           options:NSDirectoryEnumerationSkipsHiddenFiles error:nil]) {
        XSItem *i = [self itemAt:u];
        if (i) [items addObject:i];
    }
    if ([folder.URLByStandardizingPath.path isEqualToString:_root.path]) {   // the opened folders, in the root
        for (NSURL *u in _opened) {
            XSItem *i = [self itemAt:u];
            i.location = YES;
            if (i) [items addObject:i];
        }
    }
    return [self sorted:items sort:sort];
}

- (NSArray<XSItem *> *)search:(NSString *)text {
    NSMutableArray *hits = [NSMutableArray new];
    for (NSURL *root in self.roots) {
        NSDirectoryEnumerator *e = [_fm enumeratorAtURL:root includingPropertiesForKeys:nil
                                                options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:nil];
        for (NSURL *u in e) {
            if (![u.lastPathComponent localizedStandardContainsString:text]) continue;
            XSItem *i = [self itemAt:u];
            if (i) [hits addObject:i];
        }
    }
    return [self sorted:hits sort:XSSortDate];
}

- (NSArray<XSItem *> *)itemsFor:(NSString *)key {
    NSMutableArray *items = [NSMutableArray new];
    for (NSString *rel in [NSUserDefaults.standardUserDefaults stringArrayForKey:key]) {
        XSItem *i = [self itemAt:[self absolute:rel]];
        if (i) [items addObject:i];
    }
    return items;
}

- (NSArray<XSItem *> *)recents { return [self itemsFor:kRecents]; }
- (NSArray<XSItem *> *)favorites { return [self sorted:[self itemsFor:kFavorites] sort:XSSortName]; }

- (NSArray<NSURL *> *)allFolders {
    NSMutableArray *out = [NSMutableArray array];
    __block void (^walk)(NSURL *);
    __weak __block void (^weakWalk)(NSURL *);
    weakWalk = walk = ^(NSURL *folder) {
        for (XSItem *i in [self itemsIn:folder sort:XSSortName]) {
            if (i.kind != XSItemFolder || i.location) continue;
            [out addObject:i.url];
            weakWalk(i.url);
        }
    };
    for (NSURL *root in self.roots) {   // the library, then each opened folder with what is in it
        [out addObject:root];
        walk(root);
    }
    return out;
}

#pragma mark - Recents and favorites (by path in the library; kept up to date on rename and move)

- (void)update:(NSString *)key with:(NSArray *(^)(NSArray<NSString *> *))change {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setObject:change([d stringArrayForKey:key] ?: @[]) forKey:key];
}

- (void)noteOpened:(NSURL *)url {
    NSString *rel = [self relative:url];
    [self update:kRecents with:^NSArray *(NSArray<NSString *> *list) {
        NSMutableArray *l = [list mutableCopy];
        [l removeObject:rel];
        [l insertObject:rel atIndex:0];
        return [l subarrayWithRange:NSMakeRange(0, MIN(l.count, kMaxRecents))];
    }];
}

- (NSString *)storedPathOf:(NSURL *)url { return [self relative:url]; }
- (NSURL *)urlOfStoredPath:(NSString *)path { return [self absolute:path]; }

- (NSInteger)lastPageOf:(NSURL *)note {
    return [[NSUserDefaults.standardUserDefaults dictionaryForKey:kLastPages][[self relative:note]] integerValue];
}

- (void)setLastPage:(NSInteger)page of:(NSURL *)note {
    NSMutableDictionary *d = [[NSUserDefaults.standardUserDefaults dictionaryForKey:kLastPages] ?: @{} mutableCopy];
    NSString *key = [self relative:note];
    if (page <= 0) [d removeObjectForKey:key]; else d[key] = @(page);
    if (d.count > kMaxLastPages) {   // bounded: the notes not among the recents go first
        NSArray *recent = [NSUserDefaults.standardUserDefaults stringArrayForKey:kRecents] ?: @[];
        for (NSString *k in d.allKeys) if (d.count > kMaxLastPages && ![recent containsObject:k]) [d removeObjectForKey:k];
    }
    [NSUserDefaults.standardUserDefaults setObject:d forKey:kLastPages];
}

- (BOOL)isFavorite:(XSItem *)item {
    return [[NSUserDefaults.standardUserDefaults stringArrayForKey:kFavorites] containsObject:item.relativePath];
}

- (void)setFavorite:(BOOL)favorite item:(XSItem *)item {
    [self update:kFavorites with:^NSArray *(NSArray<NSString *> *list) {
        NSMutableArray *l = [list mutableCopy];
        [l removeObject:item.relativePath];
        if (favorite) [l addObject:item.relativePath];
        return l;
    }];
    [self changed];
}

// A rename or move: the lists follow (the item itself, and everything below a folder).
- (void)moved:(NSString *)from to:(NSString *)to {
    [NSNotificationCenter.defaultCenter postNotificationName:XSLibraryItemMoved object:self
                                                    userInfo:@{XSMovedFrom: [self absolute:from], XSMovedTo: [self absolute:to]}];
    NSDictionary *pages = [NSUserDefaults.standardUserDefaults dictionaryForKey:kLastPages];
    if (pages.count) {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        [pages enumerateKeysAndObjectsUsingBlock:^(NSString *p, id page, BOOL *stop) {
            if ([p isEqualToString:from]) d[to] = page;
            else if ([p hasPrefix:[from stringByAppendingString:@"/"]]) d[[to stringByAppendingString:[p substringFromIndex:from.length]]] = page;
            else d[p] = page;
        }];
        [NSUserDefaults.standardUserDefaults setObject:d forKey:kLastPages];
    }
    for (NSString *key in @[kRecents, kFavorites]) {
        [self update:key with:^NSArray *(NSArray<NSString *> *list) {
            NSMutableArray *l = [NSMutableArray new];
            for (NSString *p in list) {
                if ([p isEqualToString:from]) [l addObject:to];
                else if ([p hasPrefix:[from stringByAppendingString:@"/"]]) [l addObject:[to stringByAppendingString:[p substringFromIndex:from.length]]];
                else [l addObject:p];
            }
            return l;
        }];
    }
}

#pragma mark - Changing

- (NSURL *)freeURLIn:(NSURL *)folder name:(NSString *)name extension:(NSString *)extension {
    NSString *(^file)(NSString *) = ^(NSString *base) { return extension.length ? [base stringByAppendingPathExtension:extension] : base; };
    NSURL *u = [folder URLByAppendingPathComponent:file(name)];
    for (int n = 2; [_fm fileExistsAtPath:u.path]; n++) {
        u = [folder URLByAppendingPathComponent:file([NSString stringWithFormat:@"%@ (%d)", name, n])];
    }
    return u;
}

// File operations go through NSFileCoordinator: the Files app may look at the same folder.
- (BOOL)coordinateMove:(NSURL *)from to:(NSURL *)to copy:(BOOL)copy error:(NSError **)error {
    __block BOOL ok = NO;
    __block NSError *inner = nil;
    NSError *outer = nil;
    NSFileCoordinator *c = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [c coordinateWritingItemAtURL:from options:copy ? 0 : NSFileCoordinatorWritingForMoving
                 writingItemAtURL:to options:NSFileCoordinatorWritingForReplacing error:&outer
                       byAccessor:^(NSURL *a, NSURL *b) {
        ok = copy ? [self->_fm copyItemAtURL:a toURL:b error:&inner] : [self->_fm moveItemAtURL:a toURL:b error:&inner];
        if (ok && !copy) [c itemAtURL:a didMoveToURL:b];
    }];
    if (error) *error = outer ?: inner;
    return ok && !outer;
}

- (nullable NSURL *)newNoteIn:(NSURL *)folder error:(NSError **)error {
    NSURL *u = [self freeURLIn:folder name:[XSDocument defaultName] extension:@"xopp"];
    if (![XSDocument createNoteAt:u error:error]) return nil;
    [self changed];
    return u;
}

- (nullable NSURL *)newFolderIn:(NSURL *)folder error:(NSError **)error {
    NSURL *u = [self freeURLIn:folder name:@"Neuer Ordner" extension:@""];
    if (![_fm createDirectoryAtURL:u withIntermediateDirectories:NO attributes:nil error:error]) return nil;
    [self changed];
    return u;
}

- (nullable NSURL *)rename:(XSItem *)item to:(NSString *)name error:(NSError **)error {
    name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!name.length || [name containsString:@"/"] || [name hasPrefix:@"."]) {
        if (error) *error = Fail(@"Dieser Name ist nicht möglich.");
        return nil;
    }
    NSString *file = item.kind == XSItemNote ? [name stringByAppendingPathExtension:@"xopp"] : name;
    NSURL *to = [item.url.URLByDeletingLastPathComponent URLByAppendingPathComponent:file];
    if ([to isEqual:item.url]) return to;
    if ([_fm fileExistsAtPath:to.path]) {
        if (error) *error = Fail([NSString stringWithFormat:@"„%@“ gibt es hier schon.", name]);
        return nil;
    }
    if (![self coordinateMove:item.url to:to copy:NO error:error]) return nil;
    [self moved:item.relativePath to:[self relative:to]];
    [self changed];
    return to;
}

- (nullable NSURL *)duplicate:(XSItem *)item error:(NSError **)error {
    NSString *base = item.kind == XSItemFolder || item.kind == XSItemOther ? item.url.lastPathComponent.stringByDeletingPathExtension
                                                                           : item.url.URLByDeletingPathExtension.lastPathComponent;
    NSString *ext = item.kind == XSItemFolder ? @"" : item.url.pathExtension;
    NSURL *to = [self freeURLIn:item.url.URLByDeletingLastPathComponent name:[base stringByAppendingString:@" - Kopie"] extension:ext];
    if (![self coordinateMove:item.url to:to copy:YES error:error]) return nil;
    [self changed];
    return to;
}

- (NSArray<NSURL *> *)move:(NSArray<XSItem *> *)items to:(NSURL *)folder error:(NSError **)error {
    NSMutableArray *moved = [NSMutableArray new];
    NSString *target = folder.URLByStandardizingPath.path;
    for (XSItem *i in items) {
        if (i.location) continue;   // an opened folder stays where it is
        NSString *path = i.url.path;
        if ([target isEqualToString:path] || [target hasPrefix:[path stringByAppendingString:@"/"]]) continue; // into itself
        if ([i.url.URLByDeletingLastPathComponent.URLByStandardizingPath.path isEqualToString:target]) continue; // already there
        NSURL *to = [folder URLByAppendingPathComponent:i.url.lastPathComponent];
        if ([_fm fileExistsAtPath:to.path]) {
            if (error) *error = Fail([NSString stringWithFormat:@"„%@“ gibt es im Ziel schon.", i.url.lastPathComponent]);
            continue;
        }
        if ([self coordinateMove:i.url to:to copy:NO error:error]) {
            [self moved:i.relativePath to:[self relative:to]];
            [moved addObject:to];
        }
    }
    [self changed];
    return moved;
}

- (nullable id)trash:(NSArray<XSItem *> *)items error:(NSError **)error {
    XSTrashToken *token = [XSTrashToken new];
    NSMutableArray *moves = [NSMutableArray new];
    for (XSItem *i in items) {
        if (i.location) continue;   // an opened folder is removed from the library, never deleted from here
        NSURL *place = [self freeURLIn:_trash name:i.url.lastPathComponent.stringByDeletingPathExtension extension:i.url.pathExtension];
        if ([self coordinateMove:i.url to:place copy:NO error:error]) [moves addObject:@[place, i.url]];
    }
    token.moves = moves;
    [self changed];
    return moves.count ? token : nil;
}

- (nullable id)keepCopiesOf:(NSArray<NSURL *> *)copies andTrash:(NSArray<NSURL *> *)files error:(NSError **)error {
    XSTrashToken *token = [XSTrashToken new];
    NSMutableArray *moves = [NSMutableArray new];
    // copies first: nothing is moved away unless every current version is kept
    for (NSURL *u in copies) {
        NSURL *place = [self freeURLIn:_trash name:u.lastPathComponent.stringByDeletingPathExtension extension:u.pathExtension];
        if (![self coordinateMove:u to:place copy:YES error:error]) { [self undoTrash:[self token:moves]]; return nil; }
        [moves addObject:@[place, u, @YES]];
    }
    for (NSURL *u in files) {
        NSURL *place = [self freeURLIn:_trash name:u.lastPathComponent.stringByDeletingPathExtension extension:u.pathExtension];
        if (![self coordinateMove:u to:place copy:NO error:error]) { [self undoTrash:[self token:moves]]; return nil; }
        [moves addObject:@[place, u]];
    }
    token.moves = moves;
    [self changed];
    return token;
}

- (XSTrashToken *)token:(NSArray *)moves {
    XSTrashToken *t = [XSTrashToken new];
    t.moves = moves;
    return t;
}

- (void)undoTrash:(id)token {
    for (NSArray *m in ((XSTrashToken *)token).moves) {
        if (m.count > 2) {   // a kept copy: it replaces what is at its place now
            NSError *e = nil;
            [_fm removeItemAtURL:m[1] error:nil];
            if (![self coordinateMove:m[0] to:m[1] copy:NO error:&e]) NSLog(@"undo trash: %@", e);
            continue;
        }
        NSURL *back = [_fm fileExistsAtPath:[m[1] path]]
            ? [self freeURLIn:[m[1] URLByDeletingLastPathComponent] name:[m[1] lastPathComponent].stringByDeletingPathExtension
                    extension:[m[1] pathExtension]]
            : m[1];
        NSError *e = nil;
        if (![self coordinateMove:m[0] to:back copy:NO error:&e]) NSLog(@"undo trash: %@", e);
    }
    [self changed];
}

- (nullable NSURL *)noteForPDF:(NSURL *)pdf error:(NSError **)error {
    NSURL *note = [self freeURLIn:pdf.URLByDeletingLastPathComponent name:pdf.URLByDeletingPathExtension.lastPathComponent extension:@"xopp"];
    if (![XSDocument createNoteAt:note forPDF:pdf error:error]) return nil;
    [self changed];
    return note;
}

- (nullable NSURL *)saveCopyOf:(NSURL *)file into:(NSURL *)folder error:(NSError **)error {
    NSURL *to = [self freeURLIn:folder name:file.URLByDeletingPathExtension.lastPathComponent extension:file.pathExtension];
    if (![self coordinateMove:file to:to copy:YES error:error]) return nil;
    [self changed];
    return to;
}

- (nullable NSURL *)import:(NSURL *)source into:(NSURL *)folder error:(NSError **)error {
    BOOL scoped = [source startAccessingSecurityScopedResource];
    NSURL *to = [self freeURLIn:folder name:source.URLByDeletingPathExtension.lastPathComponent extension:source.pathExtension];
    __block BOOL ok = NO;
    __block NSError *inner = nil;
    NSError *outer = nil;
    [[[NSFileCoordinator alloc] initWithFilePresenter:nil] coordinateReadingItemAtURL:source options:NSFileCoordinatorReadingWithoutChanges
        error:&outer byAccessor:^(NSURL *from) {
        ok = [self->_fm copyItemAtURL:from toURL:to error:&inner];
    }];
    if (scoped) [source stopAccessingSecurityScopedResource];
    if (!ok || outer) {
        if (error) *error = outer ?: inner;
        return nil;
    }
    [self changed];
    if ([to.pathExtension.lowercaseString isEqualToString:@"pdf"]) return [self noteForPDF:to error:error];
    return to;
}

@end
