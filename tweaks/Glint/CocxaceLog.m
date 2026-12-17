#import "CocxaceLog.h"
#import <UIKit/UIKit.h>
#import <sys/file.h>
#import <sys/sysctl.h>
#import <fcntl.h>
#import <unistd.h>

// Shared JSON log for all Cocxace tweaks.
// Path: /var/mobile/Library/Logs/cocxace/logs.json
// Keeps the last 500 entries so the file never grows unbounded.
// Cross-process safe via flock on logs.lock.
static NSString * const kCocxaceLogDir  = @"/var/mobile/Library/Logs/cocxace";
static NSString * const kCocxaceLogPath = @"/var/mobile/Library/Logs/cocxace/logs.json";
static NSString * const kCocxaceLockPath = @"/var/mobile/Library/Logs/cocxace/logs.lock";
static dispatch_queue_t kCocxaceLogQueue = nil;

static NSString *CocxaceHardwareModel(void) {
    size_t size = 0;
    if (sysctlbyname("hw.machine", NULL, &size, NULL, 0) != 0 || size == 0) return @"unknown";
    char *machine = malloc(size + 1);
    if (!machine) return @"unknown";
    NSString *result = @"unknown";
    if (sysctlbyname("hw.machine", machine, &size, NULL, 0) == 0) {
        machine[size] = '\0';
        NSString *s = [NSString stringWithUTF8String:machine];
        if (s) result = s;
    }
    free(machine);
    return result;
}

void CocxaceLogEvent(NSString *tweak, NSString *level, NSString *event, NSString *detail) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        kCocxaceLogQueue = dispatch_queue_create("com.cocxace.logs", DISPATCH_QUEUE_SERIAL);
    });
    if (!kCocxaceLogQueue) return;

    NSString *t = tweak ?: @"unknown";
    NSString *l = level ?: @"info";
    NSString *e = event ?: @"event";
    NSString *d = detail ?: @"";
    NSString *proc = [[NSProcessInfo processInfo] processName] ?: @"unknown";

    NSString *model = CocxaceHardwareModel();
    NSString *ios = @"";
    @try { ios = [[[UIDevice currentDevice] systemVersion] copy] ?: @""; } @catch (NSException *ignored) {}

    dispatch_async(kCocxaceLogQueue, ^{
        @try {
            NSFileManager *fm = [NSFileManager defaultManager];
            if (![fm fileExistsAtPath:kCocxaceLogDir]) {
                [fm createDirectoryAtPath:kCocxaceLogDir withIntermediateDirectories:YES attributes:nil error:NULL];
            }

            int lockFD = open([kCocxaceLockPath fileSystemRepresentation], O_CREAT | O_RDWR, 0644);
            if (lockFD >= 0) flock(lockFD, LOCK_EX);

            NSMutableArray *entries = [NSMutableArray array];
            NSData *existing = [NSData dataWithContentsOfFile:kCocxaceLogPath];
            if (existing.length > 0) {
                id parsed = [NSJSONSerialization JSONObjectWithData:existing options:NSJSONReadingMutableContainers error:NULL];
                if ([parsed isKindOfClass:[NSArray class]]) entries = parsed;
            }

            NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
            fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            fmt.dateFormat = @"yyyy-MM-dd'T'HH:mm:ssZ";
            NSString *now = [fmt stringFromDate:[NSDate date]];

            [entries addObject:@{
                @"time": now,
                @"tweak": t,
                @"level": l,
                @"event": e,
                @"process": proc,
                @"device": model,
                @"ios": ios,
                @"detail": d
            }];
            while (entries.count > 500) [entries removeObjectAtIndex:0];

            NSData *out = [NSJSONSerialization dataWithJSONObject:entries options:NSJSONWritingPrettyPrinted error:NULL];
            if (out) [out writeToFile:kCocxaceLogPath atomically:YES];

            if (lockFD >= 0) {
                flock(lockFD, LOCK_UN);
                close(lockFD);
            }
        } @catch (NSException *exception) {
            // Logging must never affect the tweak itself.
        }
    });
}
