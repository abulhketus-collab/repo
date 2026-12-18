#import "GlintTimerModule.h"
#import "GlintPrefs.h"
#import "GlintStateManager.h"
#import <objc/runtime.h>
#import <os/log.h>
#import "CocxaceLog.h"

static NSTimer *_pollTimer = nil;
static NSInteger _remaining = -1;
static BOOL _wasActive = NO;
static BOOL _finishFired = NO;
static NSDate *gTimerEndDate = nil;
static NSDate *gHookedEndDate = nil;
static NSInteger gMissedReads = 0;

static IMP gOrigSetEndDate = NULL;
static void TimerPoll(void);

#define GlintTLog(fmt, ...) \
    do { if ([GlintPrefs debugEnabled]) \
        NSLog(@"[GlintTimer] %@: " fmt, @(__PRETTY_FUNCTION__), ##__VA_ARGS__); } while (0)

// SpringBoard's SBLockScreenTimerViewController receives -setEndDate: directly
// whenever the user starts, pauses, or cancels a Clock countdown timer on iOS 10-12.
static void hook_sbTimerSetEndDate(id self, SEL _cmd, id endDate) {
    if (gOrigSetEndDate) {
        ((void (*)(id, SEL, id))gOrigSetEndDate)(self, _cmd, endDate);
    }
    @try {
        if ([endDate isKindOfClass:[NSDate class]]) {
            gHookedEndDate = [(NSDate *)endDate copy];
            gTimerEndDate = gHookedEndDate;
            gMissedReads = 0;
        } else {
            gHookedEndDate = nil;
            gTimerEndDate = nil;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            TimerPoll();
        });
    } @catch (NSException *e) {
    }
}

#pragma mark - Deep search helpers

static void TimerDeepSearch(id node, NSString *path, NSDate **endDate, CGFloat *secondsLeft, BOOL *paused) {
    if (!node) return;
    @try {
        if ([node isKindOfClass:[NSDictionary class]]) {
            NSDictionary *dict = (NSDictionary *)node;
            for (NSString *key in dict) {
                NSString *lk = key.lowercaseString;
                id val = dict[key];

                if ([val isKindOfClass:[NSNumber class]] &&
                    ([lk containsString:@"secondsremaining"] ||
                     [lk containsString:@"timeleft"] ||
                     [lk containsString:@"remainingtime"])) {
                    CGFloat v = [(NSNumber *)val doubleValue];
                    if (v > 0 && v < 86400.0 && *secondsLeft < 0) *secondsLeft = v;
                }

                if ([val isKindOfClass:[NSDate class]] &&
                    ([lk containsString:@"enddate"] ||
                     [lk containsString:@"firedate"] ||
                     [lk containsString:@"targetdate"] ||
                     [lk containsString:@"countdowndate"])) {
                    NSTimeInterval delta = [(NSDate *)val timeIntervalSinceNow];
                    if (delta > 0 && delta < 86400.0 && !*endDate) *endDate = val;
                }

                if ([val isKindOfClass:[NSNumber class]] &&
                    ([lk isEqualToString:@"paused"] || [lk isEqualToString:@"ispaused"])) {
                    if ([(NSNumber *)val boolValue]) *paused = YES;
                }

                TimerDeepSearch(val, [path stringByAppendingFormat:@"/%@", key], endDate, secondsLeft, paused);
            }
        } else if ([node isKindOfClass:[NSArray class]]) {
            for (id item in (NSArray *)node) {
                TimerDeepSearch(item, path, endDate, secondsLeft, paused);
            }
        }
    } @catch (NSException *e) {
        GlintTLog(@"deep search exception: %@", e);
    }
}

static NSInteger TimerComputeRemaining(void) {
    if (gHookedEndDate) {
        NSTimeInterval delta = [gHookedEndDate timeIntervalSinceNow];
        if (delta > 0.0 && delta < 86400.0) {
            return (NSInteger)ceil(delta);
        }
        if (delta <= 0.0) {
            gHookedEndDate = nil;
            return 0;
        }
    }

    NSInteger result = -1;
    @try {
        NSArray *domains = @[@"com.apple.mobiletimerd", @"com.apple.mobiletimer"];
        NSArray *candidateKeys = @[@"timerState", @"timer", @"timers", @"countdown", @"countdownTimer", @"state"];
        for (NSString *dom in domains) {
            for (NSString *ck in candidateKeys) {
                CFTypeRef raw = CFPreferencesCopyAppValue((__bridge CFStringRef)ck, (__bridge CFStringRef)dom);
                if (!raw) continue;
                @autoreleasepool {
                    NSDictionary *dict = nil;
                    if (CFGetTypeID(raw) == CFDictionaryGetTypeID()) {
                        dict = [(__bridge NSDictionary *)raw copy];
                    } else if (CFGetTypeID(raw) == CFArrayGetTypeID()) {
                        dict = @{@"__wrapped": (__bridge NSArray *)raw};
                    }
                    if (dict) {
                        NSDate *endDate = nil;
                        CGFloat secondsLeft = -1.0;
                        BOOL paused = NO;
                        TimerDeepSearch(dict, ck, &endDate, &secondsLeft, &paused);
                        if (endDate && !paused) {
                            gTimerEndDate = endDate;
                            gMissedReads = 0;
                            CGFloat delta = (CGFloat)[endDate timeIntervalSinceNow];
                            if (delta > 0 && delta < 86400.0) result = (NSInteger)ceil(delta);
                        } else if (secondsLeft > 0 && !paused) {
                            gMissedReads = 0;
                            result = (NSInteger)ceil(secondsLeft);
                        }
                    }
                }
                CFRelease(raw);
                if (result > 0) return result;
            }
        }
    } @catch (NSException *e) {
        GlintTLog(@"compute remaining exception: %@", e);
    }
    return result;
}

#pragma mark - Poll

static void TimerPoll(void) {
    if (![GlintPrefs boolForKey:@"glintShowTimer" defaultValue:YES]) {
        if (_wasActive) {
            _wasActive = NO;
            _remaining = -1;
            dispatch_async(dispatch_get_main_queue(), ^{
                [[GlintStateManager sharedManager] removeStatesOfType:GlintStateTimer];
            });
        }
        return;
    }

    NSInteger remaining = TimerComputeRemaining();

    if (remaining < 0 && gTimerEndDate) {
        NSTimeInterval delta = [gTimerEndDate timeIntervalSinceNow];
        if (delta > 0) {
            remaining = (NSInteger)ceil(delta);
        } else {
            remaining = 0;
        }
        gMissedReads++;
        if (gMissedReads >= 3) gTimerEndDate = nil;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        if (remaining > 0) {
            _remaining = remaining;
            _finishFired = NO;
            if (!_wasActive) GlintTLog(@"native timer detected, %ld s left", (long)remaining);
            _wasActive = YES;
            [[GlintStateManager sharedManager] updateTimerState];
        } else {
            if (_wasActive && !_finishFired) {
                _finishFired = YES;
                [[GlintStateManager sharedManager] timerDidFinish];
            }
            if (_wasActive && remaining < 0) {
                _wasActive = NO;
                _remaining = -1;
                [[GlintStateManager sharedManager] removeStatesOfType:GlintStateTimer];
            }
        }
    });
}

@implementation GlintTimerModule

+ (void)install {
    @try {
        Class tvc = NSClassFromString(@"SBLockScreenTimerViewController");
        if (tvc && !gOrigSetEndDate) {
            Method m = class_getInstanceMethod(tvc, @selector(setEndDate:));
            if (m) {
                gOrigSetEndDate = method_setImplementation(m, (IMP)hook_sbTimerSetEndDate);
            }
        }
    } @catch (NSException *e) {
        CocxaceLog(@"Glint", @"error", @"timer_hook", @"%@", e);
    }

    if (_pollTimer) return;
    _pollTimer = [NSTimer timerWithTimeInterval:1.0 target:self selector:@selector(pollTick) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_pollTimer forMode:NSRunLoopCommonModes];
    TimerPoll();
    GlintTLog(@"installed");
}

+ (void)pollTick {
    TimerPoll();
}

+ (void)uninstall {
    if (gOrigSetEndDate) {
        Class tvc = NSClassFromString(@"SBLockScreenTimerViewController");
        Method m = tvc ? class_getInstanceMethod(tvc, @selector(setEndDate:)) : NULL;
        if (m) method_setImplementation(m, gOrigSetEndDate);
        gOrigSetEndDate = NULL;
    }
    if (_pollTimer) {
        [_pollTimer invalidate];
        _pollTimer = nil;
    }
    _remaining = -1;
    _wasActive = NO;
    gHookedEndDate = nil;
    gTimerEndDate = nil;
}

+ (NSInteger)remainingSeconds {
    return _remaining;
}

@end
