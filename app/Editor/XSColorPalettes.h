// Installation-wide palette library; an editor keeps its own immutable snapshot.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@interface XSColorPalette : NSObject
@property (nonatomic, readonly) NSString *identifier;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSArray<NSNumber *> *rgb;
@property (nonatomic, readonly) NSArray<UIColor *> *colors;
@property (nonatomic, readonly) NSArray<NSString *> *colorNames;
- (instancetype)initWithID:(NSString *)identifier name:(NSString *)name rgb:(NSArray<NSNumber *> *)rgb;
@end

@interface XSColorPalettes : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) NSArray<XSColorPalette *> *palettes;
/// Empty string means the original, tool-specific colors.
@property (nonatomic, copy) NSString *defaultID;
- (nullable XSColorPalette *)paletteWithID:(NSString *)identifier;
- (void)put:(XSColorPalette *)palette;
- (void)remove:(NSString *)identifier;
@end
NS_ASSUME_NONNULL_END
