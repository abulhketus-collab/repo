#import "GlintPrefs.h"
#import "GlintStateManager.h"
#import "GlintWindow.h"
#import "GlintBannerObserver.h"
#import "GlintMediaObserver.h"
#import "GlintPowerObserver.h"
#import "GlintTorchObserver.h"
#import "GlintTimerModule.h"
#import "GlintState.h"
#import <os/log.h>
#import "CocxaceLog.h"

#define GlintXLog(fmt, ...) \
    do { if ([GlintPrefs debugEnabled]) \
        NSLog(@"[Glint.xm] %@: " fmt, @(__PRETTY_FUNCTION__), ##__VA_ARGS__); } while (0)

// Run one startup step in isolation: a broken optional module must never
// disable the whole island (or worse, SpringBoard).
static void GlintRunStep(NSString *name, void (^block)(void)) {
    @try {
        if (block) block();
    } @catch (NSException *e) {
        NSLog(@"[Glint] startup step %@ failed: %@", name, e);
        CocxaceLog(@"Glint", @"error", @"startup_step", @"%@: %@", name, e);
    }
}

static void GlintShowGreeting(void) {
    // One-shot "Glint" pill on launch, low priority so real events win.
    @try {
        GlintState *s = [[GlintState alloc] initWithType:GlintStateNotification
                                                        key:@"glint-greeting"
                                                 priority:500];
        s.title = @"Glint 1.2.9";
        s.subtitle = @"Dynamic Island active";
        s.persistent = NO;
        s.timestamp = CACurrentMediaTime();
        [[GlintStateManager sharedManager] addState:s];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[GlintStateManager sharedManager] removeStateWithKey:@"glint-greeting"];
        });
    } @catch (NSException *e) {
        CocxaceLog(@"Glint", @"error", @"greeting", @"%@", e);
    }
}

%group GlintGroup

%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    if ([GlintPrefs boolForKey:@"safetyDisabled" defaultValue:NO]) return;
    if (![GlintPrefs boolForKey:@"enableGlint" defaultValue:YES]) return;
    // v1.2.9: the island geometry is fixed, so iOS 10 support is always on
    // (no experimental toggle required). Every step is isolated below.
    // Force defaults + one-time migration before any feature checks prefs.
    @try { [GlintPrefs sharedPrefs]; } @catch (NSException *e) {}
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try {
            if ([GlintPrefs boolForKey:@"safetyDisabled" defaultValue:NO]) return;
            if (![GlintPrefs boolForKey:@"enableGlint" defaultValue:YES]) return;

            GlintRunStep(@"state-manager", ^{ [[GlintStateManager sharedManager] setupIfEnabled]; });
            GlintRunStep(@"media-observer", ^{ [GlintMediaObserver install]; });
            GlintRunStep(@"power-observer", ^{ [GlintPowerObserver install]; });
            GlintRunStep(@"torch-observer", ^{ [GlintTorchObserver install]; });
            GlintRunStep(@"banner-observer", ^{ [GlintBannerObserver install]; });
            GlintRunStep(@"timer-module", ^{ [GlintTimerModule install]; });
            GlintRunStep(@"greeting", ^{ GlintShowGreeting(); });

            CocxaceLog(@"Glint", @"info", @"startup", @"island ready on iOS %@", [[UIDevice currentDevice] systemVersion]);
            GlintXLog(@"startup complete");
        } @catch (NSException *e) {
            // Final fail-safe: never let a startup exception loop SpringBoard.
            NSLog(@"[Glint] startup failed: %@", e);
            CocxaceLog(@"Glint", @"error", @"exception", @"startup failed: %@", e);
            @try { [GlintPrefs setBool:YES forKey:@"safetyDisabled"]; } @catch (NSException *ignored) {}
            @try { [[GlintWindow sharedWindow] destroy]; } @catch (NSException *ignored) {}
            @try { [GlintTimerModule uninstall]; } @catch (NSException *ignored) {}
        }
    });
}
%end

%hook SBBulletinBannerController
// Уточнить селектор через class-dump iOS 12.4: _presentBulletin:animated: / _presentBannerView:
- (void)_presentBulletin:(id)bulletin animated:(BOOL)animated {
    %orig;
    if (![GlintPrefs boolForKey:@"glintShowNotifications" defaultValue:YES]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[GlintStateManager sharedManager] addNotificationBulletin:bulletin];
    });
}
// Удалить состояние Glint при закрытии баннера уведомления
- (void)_dismissBannerView:(id)bannerView {
    %orig;
    id bulletin = [bannerView valueForKey:@"bulletin"];
    if (bulletin) {
        NSString *sid = [bulletin valueForKey:@"sectionID"];
        dispatch_async(dispatch_get_main_queue(), ^{
            [[GlintStateManager sharedManager] removeStateWithKey:sid ? [NSString stringWithFormat:@"notif:%@", sid] : @"notif:unknown"];
        });
    }
}
%end

%end  // %group GlintGroup

%ctor {
    CocxaceLog(@"Glint", @"info", @"launch", @"process=%@", [[NSProcessInfo processInfo] processName]);
    @autoreleasepool {
        %init(GlintGroup);
    }
}

// Деструктор: чистим окно и наблюдатели при выгрузке tweak (%c / respring)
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
