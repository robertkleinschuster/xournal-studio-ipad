#import "XSInputPolicy.h"

#import <UIKit/UIKit.h>

static NSString *const kFingerKey = @"XSFingerDrawing";
static NSString *const kPencilKey = @"XSPencilSeen";

@implementation XSInputPolicy

+ (XSInputPolicy *)shared {
    static XSInputPolicy *policy;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ policy = [XSInputPolicy new]; });
    return policy;
}

- (XSFingerDrawing)fingerDrawing {
    NSInteger v = [NSUserDefaults.standardUserDefaults integerForKey:kFingerKey];
    return v == XSFingerDrawingOn || v == XSFingerDrawingOff ? (XSFingerDrawing)v : XSFingerDrawingAutomatic;
}

- (void)setFingerDrawing:(XSFingerDrawing)v {
    [NSUserDefaults.standardUserDefaults setInteger:v forKey:kFingerKey];
}

- (BOOL)pencilSeen { return [NSUserDefaults.standardUserDefaults boolForKey:kPencilKey]; }

- (void)notePencil {
    if (!self.pencilSeen) [NSUserDefaults.standardUserDefaults setBool:YES forKey:kPencilKey];
}

- (BOOL)fingerWrites {
    switch (self.fingerDrawing) {
        case XSFingerDrawingOn: return YES;
        case XSFingerDrawingOff: return NO;
        case XSFingerDrawingAutomatic: return !self.pencilSeen && !UIPencilInteraction.prefersPencilOnlyDrawing;
    }
    return NO;
}

@end
