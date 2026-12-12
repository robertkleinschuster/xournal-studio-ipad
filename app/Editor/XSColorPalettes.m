#import "XSColorPalettes.h"

@implementation XSColorPalette
- (instancetype)initWithID:(NSString *)identifier name:(NSString *)name rgb:(NSArray<NSNumber *> *)rgb {
    if ((self = [super init])) { _identifier = [identifier copy]; _name = [name copy]; _rgb = [rgb copy]; }
    return self;
}
- (NSArray<UIColor *> *)colors {
    NSMutableArray *result = [NSMutableArray new];
    for (NSNumber *n in _rgb) {
        unsigned v = n.unsignedIntValue;
        [result addObject:[UIColor colorWithRed:((v >> 16) & 255) / 255.0 green:((v >> 8) & 255) / 255.0 blue:(v & 255) / 255.0 alpha:1]];
    }
    return result;
}
- (NSArray<NSString *> *)colorNames {
    NSMutableArray *result = [NSMutableArray new];
    NSDictionary *names = @{@0x000000:@"Schwarz", @0xffffff:@"Weiß", @0x3333cc:@"Blau", @0xff0000:@"Rot",
                           @0x008000:@"Grün", @0xff8000:@"Orange", @0x808080:@"Grau", @0xffff00:@"Gelb",
                           @0x00ff00:@"Hellgrün", @0x00c0ff:@"Hellblau", @0xff55ff:@"Pink", @0x800080:@"Violett"};
    for (NSNumber *n in _rgb) [result addObject:names[n] ?: [NSString stringWithFormat:@"#%06X", n.unsignedIntValue]];
    return result;
}
@end

@implementation XSColorPalettes {
    NSMutableArray<XSColorPalette *> *_items;
}
+ (instancetype)shared {
    static XSColorPalettes *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [self new]; });
    return store;
}
- (instancetype)init {
    if ((self = [super init])) {
        _items = [NSMutableArray new];
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSArray *saved = [defaults arrayForKey:@"XSColorPalettes"];
        for (id entry in saved) {
            if (![entry isKindOfClass:NSDictionary.class]) continue;
            id identifier = entry[@"id"], name = entry[@"name"], rgb = entry[@"rgb"];
            if (![identifier isKindOfClass:NSString.class] || ![identifier length] ||
                ![name isKindOfClass:NSString.class] || ![name length] || ![rgb isKindOfClass:NSArray.class] || ![rgb count]) continue;
            BOOL valid = YES;
            for (id value in rgb) if (![value isKindOfClass:NSNumber.class] || [value longLongValue] < 0 || [value longLongValue] > 0xffffff) valid = NO;
            if (valid && ![self paletteWithID:identifier]) [_items addObject:[[XSColorPalette alloc] initWithID:identifier name:name rgb:rgb]];
        }
        if (!saved) {
            [_items addObject:[[XSColorPalette alloc] initWithID:@"standard" name:@"Standardfarben"
                rgb:@[@0x000000, @0x3333cc, @0xff0000, @0x008000, @0xff8000, @0x808080, @0xffff00, @0x00c0ff,
                      @0x800080, @0x8b4513, @0xff55ff, @0x00ff00, @0x008080, @0xffffff]]];
            [_items addObject:[[XSColorPalette alloc] initWithID:@"markers" name:@"Leuchtfarben"
                rgb:@[@0xffff00, @0x00ff00, @0x00c0ff, @0xff55ff, @0xff8000, @0xff0000]]];
            [_items addObject:[[XSColorPalette alloc] initWithID:@"graphite" name:@"Graphit"
                rgb:@[@0x2b2b2b, @0x5a5a5a, @0x8c8c8c, @0x2f4fa8, @0xb83232, @0x2e7d32]]];
        }
        _defaultID = [defaults stringForKey:@"XSDefaultColorPalette"] ?: @"";
        if (![self paletteWithID:_defaultID]) _defaultID = @"";
    }
    return self;
}
- (NSArray<XSColorPalette *> *)palettes { return [_items copy]; }
- (XSColorPalette *)paletteWithID:(NSString *)identifier {
    for (XSColorPalette *p in _items) if ([p.identifier isEqualToString:identifier]) return p;
    return nil;
}
- (void)save {
    NSMutableArray *saved = [NSMutableArray new];
    for (XSColorPalette *p in _items) [saved addObject:@{@"id":p.identifier, @"name":p.name, @"rgb":p.rgb}];
    [NSUserDefaults.standardUserDefaults setObject:saved forKey:@"XSColorPalettes"];
    [NSUserDefaults.standardUserDefaults setObject:_defaultID forKey:@"XSDefaultColorPalette"];
    [NSNotificationCenter.defaultCenter postNotificationName:@"XSColorPalettesChanged" object:self];
}
- (void)setDefaultID:(NSString *)identifier { _defaultID = [identifier copy]; [self save]; }
- (void)put:(XSColorPalette *)palette {
    NSUInteger i = [_items indexOfObjectPassingTest:^BOOL(XSColorPalette *p, NSUInteger index, BOOL *stop) {
        return [p.identifier isEqualToString:palette.identifier];
    }];
    if (i == NSNotFound) [_items addObject:palette]; else _items[i] = palette;
    [self save];
}
- (void)remove:(NSString *)identifier {
    XSColorPalette *p = [self paletteWithID:identifier];
    if (p) [_items removeObject:p];
    if ([_defaultID isEqualToString:identifier]) _defaultID = @"";
    [self save];
}
@end
