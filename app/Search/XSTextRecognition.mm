#import "XSTextRecognition.h"

#import <Vision/Vision.h>

NSString *XSRecognizeText(CGImageRef image) {
    @autoreleasepool {
        VNRecognizeTextRequest *request = [VNRecognizeTextRequest new];
        request.recognitionLevel = VNRequestTextRecognitionLevelAccurate;
        request.recognitionLanguages = @[@"de-DE", @"en-US"];
        request.usesLanguageCorrection = YES;
        VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:image options:@{}];
        NSError *error = nil;
        if (![handler performRequests:@[request] error:&error]) {
            NSLog(@"text recognition: %@", error);
            return nil;
        }
        NSMutableArray *lines = [NSMutableArray new];
        for (VNRecognizedTextObservation *o in request.results) {
            NSString *s = [o topCandidates:1].firstObject.string;
            if (s.length) [lines addObject:s];
        }
        return [lines componentsJoinedByString:@"\n"];
    }
}
