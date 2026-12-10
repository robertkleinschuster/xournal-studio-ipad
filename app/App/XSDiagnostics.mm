#import "XSDiagnostics.h"

#import <MetricKit/MetricKit.h>

#include "xournal/base/Log.h"
#include "xournal/base/Text.h"

#include <string>

static const unsigned long long kLogLimit = 2 << 20;

static NSURL *LogsFolder() {
    NSURL *library = [NSFileManager.defaultManager URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
    return [library URLByAppendingPathComponent:@"Logs" isDirectory:YES];
}
static NSURL *LogFile() { return [LogsFolder() URLByAppendingPathComponent:@"xournal.log"]; }
static NSURL *ErrorsFile() { return [LogsFolder() URLByAppendingPathComponent:@"errors.log"]; }
static NSURL *ReportsFolder() { return [LogsFolder() URLByAppendingPathComponent:@"Diagnosen" isDirectory:YES]; }

// A file over the limit becomes "<name>.1" (the one before goes): the last two kept.
static void Rotate(NSURL *file) {
    NSNumber *size = [[NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil] objectForKey:NSFileSize];
    if (size.unsignedLongLongValue < kLogLimit) return;
    NSURL *older = [file URLByAppendingPathExtension:@"1"];
    [NSFileManager.defaultManager removeItemAtURL:older error:nil];
    [NSFileManager.defaultManager moveItemAtURL:file toURL:older error:nil];
}

static void Append(NSURL *file, std::string_view line) {
    if (FILE *f = fopen(file.fileSystemRepresentation, "a")) {
        fwrite(line.data(), 1, line.size(), f);
        if (line.empty() || line.back() != '\n') fputc('\n', f);
        fclose(f);
    }
}

static void UncaughtException(NSException *exception) {
    NSString *text = [NSString stringWithFormat:@"uncaught exception %@: %@\n%@", exception.name, exception.reason,
                      [exception.callStackSymbols componentsJoinedByString:@"\n"]];
    Append(ErrorsFile(), text.UTF8String);
}

void XSLogError(NSString *text) {
    NSLog(@"%@", text);
    xournal::LogError(text.UTF8String ?: "");
}

@interface XSDiagnostics () <MXMetricManagerSubscriber>
@end

@implementation XSDiagnostics

+ (XSDiagnostics *)shared {
    static XSDiagnostics *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [XSDiagnostics new]; });
    return shared;
}

+ (void)start {
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtURL:ReportsFolder() withIntermediateDirectories:YES attributes:nil error:nil];
    Rotate(LogFile());
    Rotate(ErrorsFile());
    NSString *path = LogFile().path;
    xournal::SetLogFile(xournal::FromUtf8(path.UTF8String));
    xournal::SetErrorSink([](std::string_view line) { Append(ErrorsFile(), line); });
    NSSetUncaughtExceptionHandler(UncaughtException);
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    xournal::Log(std::string("app: Xournal Studio ") + [info[@"CFBundleShortVersionString"] UTF8String] + " (" +
                 [info[@"CFBundleVersion"] UTF8String] + "), iPadOS " + UIDevice.currentDevice.systemVersion.UTF8String);
    [MXMetricManager.sharedManager addSubscriber:self.shared];
}

// Crashes, hangs, disk writes iOS diagnosed (delivered on a later launch): kept as they came, one file each.
- (void)didReceiveDiagnosticPayloads:(NSArray<MXDiagnosticPayload *> *)payloads {
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"yyyy-MM-dd-HHmmss";
    for (MXDiagnosticPayload *p in payloads) {
        NSString *name = [NSString stringWithFormat:@"%@-%@.json", [f stringFromDate:p.timeStampEnd ?: NSDate.date], NSUUID.UUID.UUIDString];
        [p.JSONRepresentation writeToURL:[ReportsFolder() URLByAppendingPathComponent:name] atomically:YES];
        NSString *line = [NSString stringWithFormat:@"diagnostics: %lu crash(es), %lu hang(s) reported by iOS (%@)",
                          (unsigned long)p.crashDiagnostics.count, (unsigned long)p.hangDiagnostics.count, name];
        xournal::LogError(line.UTF8String);
    }
}

+ (NSArray<NSURL *> *)files {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray *files = [NSMutableArray new];
    for (NSURL *u in @[ErrorsFile(), LogFile(), [LogFile() URLByAppendingPathExtension:@"1"]]) {
        if ([fm fileExistsAtPath:u.path]) [files addObject:u];
    }
    for (NSURL *u in [fm contentsOfDirectoryAtURL:ReportsFolder() includingPropertiesForKeys:nil options:0 error:nil] ?: @[]) {
        [files addObject:u];
    }
    return files;
}

+ (UIViewController *)shareSheetFrom:(UIBarButtonItem *)item {
    NSArray *files = [self files];
    if (!files.count) return nil;
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:files applicationActivities:nil];
    share.popoverPresentationController.barButtonItem = item;
    return share;
}

@end
