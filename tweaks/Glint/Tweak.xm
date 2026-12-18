#import "GlintPrefs.h"
#import "GlintStateManager.h"
#import "GlintWindow.h"
#import "GlintBannerObserver.h"
#import "GlintMediaObserver.h"
#import "GlintPowerObserver.h"
#import "GlintTorchObserver.h"
#import "GlintTimerModule.h"
#import "GlintState.h"
#import <CoreFoundation/CoreFoundation.h>
#import <os/log.h>
#import "CocxaceLog.h"

#define GlintXLog(fmt, ...) \
    do { if ([GlintPrefs debugEnabled]) \
        NSLog(@"[Glint.xm] %@: " fmt, @(__PRETTY_FUNCTION__), ##__VA_ARGS__); } while (0)

static BOOL gGlintBootstrapped = NO;

static void GlintRunStep(NSString *name, void (^block)(void)) {
    @try {
        if (block) block();
    } @catch (NSException *e) {
        NSLog(@"[Glint] startup step %@ failed: %@", name, e);
        CocxaceLog(@"Glint", @"error", @"startup_step", @"%@: %@", name, e);
    }
}

static void GlintShowBanner(NSString *key, NSString *title, NSString *subtitle, NSTimeInterval duration) {
    @try {
        GlintState *s = [[GlintState alloc] initWithType:GlintStateNotification
                                                     key:key
                                                priority:500];
        s.title = title;
        s.subtitle = subtitle;
        s.persistent = NO;
        s.timestamp = CACurrentMediaTime();
        [[GlintStateManager sharedManager] addState:s];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[GlintStateManager sharedManager] removeStateWithKey:key];
        });
    } @catch (NSException *e) {
        CocxaceLog(@"Glint", @"error", @"banner", @"%@", e);
    }
}

static void GlintBootstrapRuntime(BOOL showGreeting) {
    if (gGlintBootstrapped) return;
    if ([GlintPrefs boolForKey:@"safetyDisabled" defaultValue:NO]) return;
    if (![GlintPrefs boolForKey:@"enableGlint" defaultValue:YES]) return;
    gGlintBootstrapped = YES;

    @try {
        GlintRunStep(@"state-manager", ^{ [[GlintStateManager sharedManager] setupIfEnabled]; });
        GlintRunStep(@"media-observer", ^{ [GlintMediaObserver install]; });
        GlintRunStep(@"power-observer", ^{ [GlintPowerObserver install]; });
        GlintRunStep(@"torch-observer", ^{ [GlintTorchObserver install]; });
        GlintRunStep(@"banner-observer", ^{ [GlintBannerObserver install]; });
        GlintRunStep(@"timer-module", ^{ [GlintTimerModule install]; });
        if (showGreeting) {
            GlintRunStep(@"greeting", ^{
                GlintShowBanner(@"glint-greeting", @"Glint 1.3.0", @"Dynamic Island active", 3.5);
            });
        }
        CocxaceLog(@"Glint", @"info", @"startup", @"island ready on iOS %@", [[UIDevice currentDevice] systemVersion]);
        GlintXLog(@"startup complete");
    } @catch (NSException *e) {
        NSLog(@"[Glint] startup failed: %@", e);
        CocxaceLog(@"Glint", @"error", @"exception", @"startup failed: %@", e);
        gGlintBootstrapped = NO;
        @try { [GlintPrefs setBool:YES forKey:@"safetyDisabled"]; } @catch (NSException *ignored) {}
        @try { [[GlintWindow sharedWindow] destroy]; } @catch (NSException *ignored) {}
        @try { [GlintTimerModule uninstall]; } @catch (NSException *ignored) {}
    }
}

static void GlintTestDarwinCallback(CFNotificationCenterRef center, void *observer,
                                    CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (!gGlintBootstrapped) GlintBootstrapRuntime(NO);
            GlintShowBanner(@"glint-test", @"Glint Island Test", @"Dynamic Island is working!", 4.5);
        } @catch (NSException *e) {
            CocxaceLog(@"Glint", @"error", @"test_banner", @"%@", e);
        }
    });
}

%group GlintGroup

%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    @try { [GlintPrefs sharedPrefs]; } @catch (NSException *e) {}

    // Allow live-enabling from GlintSettings / Settings without a respring.
    [GlintPrefs installDarwinReloadObserver:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!gGlintBootstrapped &&
                ![GlintPrefs boolForKey:@"safetyDisabled" defaultValue:NO] &&
                [GlintPrefs boolForKey:@"enableGlint" defaultValue:YES]) {
                GlintBootstrapRuntime(YES);
            }
        });
    }];

    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                    NULL,
                                    GlintTestDarwinCallback,
                                    CFSTR("com.cocxace.glint/test"),
                                    NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        GlintBootstrapRuntime(YES);
    });
}
%end

%end  // %group GlintGroup

%ctor {
    CocxaceLog(@"Glint", @"info", @"launch", @"process=%@", [[NSProcessInfo processInfo] processName]);
    @autoreleasepool {
        %init(GlintGroup);
    }
}

__attribute__((destructor)) static void cleanupGlint(void) {
    @autoreleasepool {
        GlintXLog(@"destructor — cleaning up Glint window and observers");
        @try { [[GlintWindow sharedWindow] destroy]; } @catch (NSException *e) {}
        @try { [[GlintStateManager sharedManager] tearDown]; } @catch (NSException *e) {}
        @try { [GlintMediaObserver uninstall]; } @catch (NSException *e) {}
        @try { [GlintPowerObserver uninstall]; } @catch (NSException *e) {}
        @try { [GlintTorchObserver uninstall]; } @catch (NSException *e) {}
        @try { [GlintBannerObserver uninstall]; } @catch (NSException *e) {}
        @try { [GlintTimerModule uninstall]; } @catch (NSException *e) {}
    }
}
