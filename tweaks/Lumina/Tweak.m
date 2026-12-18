// Lumina - Always-On-Display for iOS 10.3.3 - 12.5.8 (com.cocxace.lumina)
// v1.2.9: zero-lag in-place backlight-dimming AOD engine.
//  - Intercepts SBBacklightController fade-to-0 while locked and smoothly holds
//    low hardware backlight (~0.18 / 0.12 Deep Dim) over a flat pure-black AOD
//    overlay instead of letting the display power down and violently re-waking it.
//  - Zero fullscreen window.alpha compositing (always alpha=1.0), zero blur,
//    zero animations, 1-minute boundary clock timer + live battery readout.
//  - Single tap on AOD wakes Lock Screen in 0 ms; pressing Power while AOD is
//    visible turns the screen 100% off; unlocking hides AOD on frame 0.
//  - Double-tap on Lock Screen (iOS 10-12 DashBoard / CoverSheet) toggles AOD.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreFoundation/CoreFoundation.h>
#import <os/log.h>
#import <math.h>

#import "LuminaPrefs.h"
#import "CocxaceLog.h"

#define LuminaLog(fmt, ...) \
    do { if ([LuminaPrefs sharedPrefs].debugEnabled) \
        NSLog(@"[Lumina] %s: " fmt, __PRETTY_FUNCTION__, ##__VA_ARGS__); } while (0)

#define kLuminaGestureTag         0xC0CACE1
#define kLuminaBacklightNormal    0.20f
#define kLuminaBacklightDeepDim   0.12f

static char kLuminaGestureAssocKey;

static void LuminaMarkGesture(UIGestureRecognizer *g) {
    objc_setAssociatedObject(g, &kLuminaGestureAssocKey, @(kLuminaGestureTag), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL LuminaIsMarkedGesture(UIGestureRecognizer *g) {
    id v = objc_getAssociatedObject(g, &kLuminaGestureAssocKey);
    return [v isKindOfClass:[NSNumber class]] && [v integerValue] == kLuminaGestureTag;
}

#pragma mark - Window & Host VC

@interface LuminaHostViewController : UIViewController
@end

@implementation LuminaHostViewController
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
}
@end

@interface LuminaWindow : UIWindow
@end

@implementation LuminaWindow
- (BOOL)_canAffectStatusBarAppearance { return NO; }
- (BOOL)_shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)o { return NO; }
@end

#pragma mark - AOD state

static LuminaWindow *aodWindow = nil;
static LuminaHostViewController *aodHostVC = nil;
static UILabel *aodClock = nil;
static UILabel *aodDate = nil;
static UILabel *aodBattery = nil;
static UILabel *aodHint = nil;
static NSTimer *aodTimer = nil;

static BOOL aodActive = NO;
static BOOL idleTimerPaused = NO;
static BOOL userRequestedTrueSleep = NO;
static BOOL gInLuminaBacklightCall = NO;
static NSTimeInterval suppressAutoActivateUntil = 0.0;
static NSTimeInterval aodActivatedAt = 0.0;

static NSDateFormatter *gClockFormatter = nil;
static NSDateFormatter *gDateFormatter = nil;

// Original IMPs
static void (*orig_animateBacklight5)(id self, SEL _cmd, float factor, double duration, long long source, BOOL silently, id completion);
static void (*orig_animateBacklight4)(id self, SEL _cmd, float factor, double duration, long long source, id completion);
static void (*orig_setBacklightFactor)(id self, SEL _cmd, float factor, long long source);
static void (*orig_lockSinglePress)(id self, SEL _cmd);
static void (*orig_setUILocked)(id self, SEL _cmd, BOOL locked);
static BOOL (*orig_unlockUIFromSource)(id self, SEL _cmd, int source, id options);
static BOOL (*orig_finishUIUnlock)(id self, SEL _cmd, int source, id options);
static void (*orig_lsWillAppear)(id self, SEL _cmd, BOOL animated);
static void (*orig_lsWillDisappear)(id self, SEL _cmd, BOOL animated);
static void (*orig_dbWillAppear)(id self, SEL _cmd, BOOL animated);
static void (*orig_mainPageWillAppear)(id self, SEL _cmd, BOOL animated);
static void (*orig_coverSheetWillAppear)(id self, SEL _cmd, BOOL animated);

static void LuminaUpdateFace(void);
static void LuminaTick(void);
static void LuminaActivateAOD(BOOL dimBacklight);
static void LuminaDeactivateAOD(BOOL restoreBacklight, NSTimeInterval cooldown);
static void LuminaPrepareWindow(void);
static BOOL LuminaIsDeviceLocked(void);
static BOOL LuminaIsEnabled(void);
static CGFloat LuminaEffectiveOpacity(void);
static float LuminaTargetBacklightFactor(void);

#pragma mark - Timer & Tap Targets

@interface LuminaTimerStub : NSObject
+ (instancetype)sharedStub;
- (void)theTick;
- (void)batteryChanged:(NSNotification *)note;
@end

@implementation LuminaTimerStub

+ (instancetype)sharedStub {
    static LuminaTimerStub *stub = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        stub = [[LuminaTimerStub alloc] init];
    });
    return stub;
}

- (void)theTick {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ LuminaTick(); });
        return;
    }
    LuminaTick();
}

- (void)batteryChanged:(NSNotification *)note {
    if (!aodActive) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (aodActive) LuminaUpdateFace(); });
        return;
    }
    LuminaUpdateFace();
}

@end

@interface LuminaTapTarget : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
- (void)handleWakeTap:(UITapGestureRecognizer *)recognizer;
- (void)handleLockScreenDoubleTap:(UITapGestureRecognizer *)recognizer;
@end

@implementation LuminaTapTarget

+ (instancetype)shared {
    static LuminaTapTarget *target = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        target = [[LuminaTapTarget alloc] init];
    });
    return target;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}

- (void)handleWakeTap:(UITapGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateEnded) return;
    if (!aodActive) return;
    LuminaDeactivateAOD(YES, 4.0);
    CocxaceLog(@"Lumina", @"info", @"wake_tap", @"AOD dismissed by tap");
}

- (void)handleLockScreenDoubleTap:(UITapGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateEnded) return;
    if (aodActive) {
        LuminaDeactivateAOD(YES, 3.0);
        return;
    }
    if (!LuminaIsEnabled() || !LuminaIsDeviceLocked()) return;
    LuminaActivateAOD(YES);
    CocxaceLog(@"Lumina", @"info", @"double_tap", @"AOD activated via lock screen double tap");
}

@end

#pragma mark - Prefs & SpringBoard helpers

static BOOL LuminaSafetyDisabled(void) {
    return [LuminaPrefs boolForKey:@"safetyDisabled" defaultValue:NO];
}

static BOOL LuminaIsEnabled(void) {
    if (LuminaSafetyDisabled()) return NO;
    return [LuminaPrefs boolForKey:@"enabled" defaultValue:YES];
}

static CGFloat LuminaEffectiveOpacity(void) {
    NSInteger preset = [LuminaPrefs integerForKey:@"preset" defaultValue:-1];
    if (preset == 1) return 1.0f; // Deep Dim = pure black backdrop
    NSInteger choice = [LuminaPrefs integerForKey:@"opacityChoice" defaultValue:3];
    switch (choice) {
        case 0: return 0.55f;
        case 1: return 0.70f;
        case 2: return 0.85f;
        case 3: default: return 0.96f;
    }
}

static float LuminaTargetBacklightFactor(void) {
    NSInteger preset = [LuminaPrefs integerForKey:@"preset" defaultValue:-1];
    if (preset == 1) return kLuminaBacklightDeepDim;
    return kLuminaBacklightNormal;
}

static BOOL LuminaIsDeviceLocked(void) {
    @try {
        Class mgrClass = objc_getClass("SBLockScreenManager");
        if (!mgrClass) return NO;
        SEL sharedSel = sel_registerName("sharedInstanceIfExists");
        id mgr = nil;
        if ([mgrClass respondsToSelector:sharedSel]) {
            mgr = ((id (*)(id, SEL))objc_msgSend)((id)mgrClass, sharedSel);
        }
        if (!mgr && [mgrClass respondsToSelector:sel_registerName("sharedInstance")]) {
            mgr = ((id (*)(id, SEL))objc_msgSend)((id)mgrClass, sel_registerName("sharedInstance"));
        }
        if (!mgr) return NO;
        SEL lockedSel = sel_registerName("isUILocked");
        if ([mgr respondsToSelector:lockedSel] && ((BOOL (*)(id, SEL))objc_msgSend)(mgr, lockedSel)) {
            return YES;
        }
        SEL activeSel = sel_registerName("isLockScreenActive");
        SEL visibleSel = sel_registerName("isLockScreenVisible");
        if ([mgr respondsToSelector:activeSel] && [mgr respondsToSelector:visibleSel]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(mgr, activeSel) &&
                   ((BOOL (*)(id, SEL))objc_msgSend)(mgr, visibleSel);
        }
    } @catch (NSException *e) {
    }
    return NO;
}

static BOOL LuminaIsLockedOrLocking(void) {
    if (LuminaIsDeviceLocked()) return YES;
    @try {
        Class mgrClass = objc_getClass("SBLockScreenManager");
        if (!mgrClass) return NO;
        SEL sharedSel = sel_registerName("sharedInstanceIfExists");
        id mgr = [mgrClass respondsToSelector:sharedSel]
            ? ((id (*)(id, SEL))objc_msgSend)((id)mgrClass, sharedSel) : nil;
        if (!mgr) return NO;
        SEL waitSel = sel_registerName("isWaitingToLockUI");
        if ([mgr respondsToSelector:waitSel] && ((BOOL (*)(id, SEL))objc_msgSend)(mgr, waitSel)) {
            return YES;
        }
    } @catch (NSException *e) {
    }
    return NO;
}

static id LuminaBacklightController(void) {
    Class bc = objc_getClass("SBBacklightController");
    if (!bc) return nil;
    SEL ifExists = sel_registerName("sharedInstanceIfExists");
    if ([bc respondsToSelector:ifExists]) {
        id inst = ((id (*)(id, SEL))objc_msgSend)((id)bc, ifExists);
        if (inst) return inst;
    }
    SEL sharedSel = sel_registerName("sharedInstance");
    if ([bc respondsToSelector:sharedSel]) {
        return ((id (*)(id, SEL))objc_msgSend)((id)bc, sharedSel);
    }
    return nil;
}

static void LuminaApplyBacklightFactor(float factor, double duration) {
    @try {
        id ctrl = LuminaBacklightController();
        if (!ctrl) return;
        gInLuminaBacklightCall = YES;
        if (orig_animateBacklight5) {
            orig_animateBacklight5(ctrl, sel_registerName("_animateBacklightToFactor:duration:source:silently:completion:"),
                                   factor, duration, 0LL, YES, nil);
        } else if (orig_animateBacklight4) {
            orig_animateBacklight4(ctrl, sel_registerName("animateBacklightToFactor:duration:source:completion:"),
                                   factor, duration, 0LL, nil);
        } else if (orig_setBacklightFactor) {
            orig_setBacklightFactor(ctrl, sel_registerName("setBacklightFactor:source:"), factor, 0LL);
        } else if ([ctrl respondsToSelector:sel_registerName("setBacklightFactor:source:")]) {
            ((void (*)(id, SEL, float, long long))objc_msgSend)(ctrl, sel_registerName("setBacklightFactor:source:"), factor, 0LL);
        }
        gInLuminaBacklightCall = NO;
    } @catch (NSException *e) {
        gInLuminaBacklightCall = NO;
    }
}

static void LuminaPauseIdleTimer(void) {
    if (idleTimerPaused) return;
    idleTimerPaused = YES;
    @try {
        id ctrl = LuminaBacklightController();
        if (ctrl) {
            SEL cancelLS = sel_registerName("cancelLockScreenIdleTimer");
            if ([ctrl respondsToSelector:cancelLS]) {
                ((void (*)(id, SEL))objc_msgSend)(ctrl, cancelLS);
            }
            SEL disableReason = sel_registerName("setIdleTimerDisabled:forReason:");
            if ([ctrl respondsToSelector:disableReason]) {
                ((void (*)(id, SEL, BOOL, id))objc_msgSend)(ctrl, disableReason, YES, @"com.cocxace.lumina.aod");
            }
            SEL prevent = sel_registerName("preventIdleSleep");
            if ([ctrl respondsToSelector:prevent]) {
                ((void (*)(id, SEL))objc_msgSend)(ctrl, prevent);
            }
        }
        Class idleCoord = objc_getClass("SBIdleTimerGlobalCoordinator");
        if (idleCoord && [idleCoord respondsToSelector:sel_registerName("sharedInstanceIfExists")]) {
            id coord = ((id (*)(id, SEL))objc_msgSend)((id)idleCoord, sel_registerName("sharedInstanceIfExists"));
            SEL resetSel = sel_registerName("resetIdleTimer");
            if (coord && [coord respondsToSelector:resetSel]) {
                ((void (*)(id, SEL))objc_msgSend)(coord, resetSel);
            }
        }
    } @catch (NSException *e) {
    }
}

static void LuminaResumeIdleTimer(BOOL resetLockTimer) {
    if (!idleTimerPaused && !resetLockTimer) return;
    idleTimerPaused = NO;
    @try {
        id ctrl = LuminaBacklightController();
        if (ctrl) {
            SEL disableReason = sel_registerName("setIdleTimerDisabled:forReason:");
            if ([ctrl respondsToSelector:disableReason]) {
                ((void (*)(id, SEL, BOOL, id))objc_msgSend)(ctrl, disableReason, NO, @"com.cocxace.lumina.aod");
            }
            SEL allow = sel_registerName("allowIdleSleep");
            if ([ctrl respondsToSelector:allow]) {
                ((void (*)(id, SEL))objc_msgSend)(ctrl, allow);
            }
            if (resetLockTimer) {
                SEL resetLS = sel_registerName("resetLockScreenIdleTimer");
                if ([ctrl respondsToSelector:resetLS]) {
                    ((void (*)(id, SEL))objc_msgSend)(ctrl, resetLS);
                }
            }
        }
    } @catch (NSException *e) {
    }
}

#pragma mark - AOD UI (zero offscreen alpha, zero blur, zero animations)

static void LuminaPrepareFormatters(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        gClockFormatter = [[NSDateFormatter alloc] init];
        gClockFormatter.dateFormat = @"HH:mm";
        gDateFormatter = [[NSDateFormatter alloc] init];
        gDateFormatter.dateFormat = @"EEE, d MMM";
    });
}

static void LuminaUpdateFace(void) {
    @try {
        if (!aodClock || !aodHostVC) return;
        LuminaPrepareFormatters();

        CGFloat opacity = LuminaEffectiveOpacity();
        aodHostVC.view.backgroundColor = [UIColor colorWithWhite:0.0 alpha:opacity];

        NSDate *now = [NSDate date];
        NSString *clockText = [gClockFormatter stringFromDate:now];
        if (![aodClock.text isEqualToString:clockText]) {
            aodClock.text = clockText;
        }

        BOOL showDate = [LuminaPrefs boolForKey:@"showDate" defaultValue:YES];
        if (aodDate) {
            aodDate.hidden = !showDate;
            if (showDate) {
                NSString *dateText = [gDateFormatter stringFromDate:now];
                if (![aodDate.text isEqualToString:dateText]) {
                    aodDate.text = dateText;
                }
            }
        }

        if (aodBattery) {
            UIDevice *dev = [UIDevice currentDevice];
            dev.batteryMonitoringEnabled = YES;
            float lvl = dev.batteryLevel;
            if (lvl >= 0.0f) {
                int pct = (int)lroundf(lvl * 100.0f);
                BOOL chg = (dev.batteryState == UIDeviceBatteryStateCharging || dev.batteryState == UIDeviceBatteryStateFull);
                NSString *batStr = chg ? [NSString stringWithFormat:@"⚡ %d%%", pct] : [NSString stringWithFormat:@"%d%%", pct];
                if (![aodBattery.text isEqualToString:batStr]) {
                    aodBattery.text = batStr;
                }
                aodBattery.textColor = chg
                    ? [UIColor colorWithRed:0.35 green:0.95 blue:0.52 alpha:0.85]
                    : [UIColor colorWithWhite:1.0 alpha:0.55];
                aodBattery.hidden = NO;
            } else {
                aodBattery.hidden = YES;
            }
        }
    } @catch (NSException *e) {
    }
}

static void LuminaPrepareWindow(void) {
    if (aodWindow) return;
    LuminaPrepareFormatters();

    CGRect bounds = [UIScreen mainScreen].bounds;
    if (bounds.size.width <= 0.0 || bounds.size.height <= 0.0) bounds = CGRectMake(0, 0, 320, 568);

    LuminaWindow *win = [[LuminaWindow alloc] initWithFrame:bounds];
    win.screen = [UIScreen mainScreen];
    win.windowLevel = UIWindowLevelAlert - 1.0;
    win.backgroundColor = [UIColor clearColor];
    win.opaque = NO;
    win.alpha = 1.0; // NEVER set alpha < 1.0 on a full-screen UIWindow (avoids A7 offscreen compositing!)
    win.hidden = YES;
    win.userInteractionEnabled = YES;
    win.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    aodHostVC = [[LuminaHostViewController alloc] init];
    aodHostVC.view.frame = bounds;
    aodHostVC.view.backgroundColor = [UIColor colorWithWhite:0.0 alpha:LuminaEffectiveOpacity()];
    aodHostVC.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    win.rootViewController = aodHostVC;

    CGFloat W = bounds.size.width;
    CGFloat H = bounds.size.height;

    aodClock = [[UILabel alloc] initWithFrame:CGRectMake(0, H * 0.27, W, 86)];
    aodClock.textColor = [UIColor colorWithWhite:1.0 alpha:0.94];
    aodClock.font = [UIFont systemFontOfSize:64.0 weight:UIFontWeightUltraLight];
    aodClock.textAlignment = NSTextAlignmentCenter;
    aodClock.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    aodClock.userInteractionEnabled = NO;
    [aodHostVC.view addSubview:aodClock];

    aodDate = [[UILabel alloc] initWithFrame:CGRectMake(0, H * 0.27 + 90.0, W, 24)];
    aodDate.textColor = [UIColor colorWithWhite:1.0 alpha:0.70];
    aodDate.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightMedium];
    aodDate.textAlignment = NSTextAlignmentCenter;
    aodDate.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    aodDate.userInteractionEnabled = NO;
    [aodHostVC.view addSubview:aodDate];

    aodBattery = [[UILabel alloc] initWithFrame:CGRectMake(0, H * 0.27 + 122.0, W, 20)];
    aodBattery.textColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    aodBattery.font = [UIFont monospacedDigitSystemFontOfSize:13.0 weight:UIFontWeightMedium];
    aodBattery.textAlignment = NSTextAlignmentCenter;
    aodBattery.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    aodBattery.userInteractionEnabled = NO;
    [aodHostVC.view addSubview:aodBattery];

    aodHint = [[UILabel alloc] initWithFrame:CGRectMake(0, H - 38.0, W, 18)];
    aodHint.text = @"Tap to wake  ·  Power to sleep";
    aodHint.textColor = [UIColor colorWithWhite:1.0 alpha:0.26];
    aodHint.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightRegular];
    aodHint.textAlignment = NSTextAlignmentCenter;
    aodHint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    aodHint.userInteractionEnabled = NO;
    [aodHostVC.view addSubview:aodHint];

    // Single tap on AOD immediately wakes normal Lock Screen with 0ms lag.
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:[LuminaTapTarget shared]
                                                                       action:@selector(handleWakeTap:)];
    tap.numberOfTapsRequired = 1;
    tap.numberOfTouchesRequired = 1;
    LuminaMarkGesture(tap);
    [aodHostVC.view addGestureRecognizer:tap];

    aodWindow = win;
}

static void LuminaStartTimer(void) {
    if (aodTimer) return;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval untilMinute = 60.0 - fmod(now, 60.0) + 0.05;
    aodTimer = [NSTimer timerWithTimeInterval:60.0
                                      target:[LuminaTimerStub sharedStub]
                                    selector:@selector(theTick)
                                    userInfo:nil
                                     repeats:YES];
    [aodTimer setFireDate:[NSDate dateWithTimeIntervalSinceNow:untilMinute]];
    [[NSRunLoop mainRunLoop] addTimer:aodTimer forMode:NSRunLoopCommonModes];
}

static void LuminaStopTimer(void) {
    if (aodTimer) {
        [aodTimer invalidate];
        aodTimer = nil;
    }
}

static void LuminaTick(void) {
    if (!aodActive) return;
    if ((CACurrentMediaTime() - aodActivatedAt > 2.5) && !LuminaIsDeviceLocked()) {
        LuminaDeactivateAOD(YES, 2.0);
        return;
    }
    LuminaUpdateFace();
}

#pragma mark - AOD activation / deactivation

static void LuminaActivateAOD(BOOL dimBacklight) {
    if (!LuminaIsEnabled()) return;
    if (!LuminaIsLockedOrLocking()) return;

    aodActive = YES;
    userRequestedTrueSleep = NO;
    aodActivatedAt = CACurrentMediaTime();

    LuminaPrepareWindow();
    CGRect bounds = [UIScreen mainScreen].bounds;
    if (bounds.size.width > 0.0 && bounds.size.height > 0.0) {
        aodWindow.frame = bounds;
        aodHostVC.view.frame = bounds;
    }
    LuminaUpdateFace();
    aodWindow.hidden = NO;

    LuminaStartTimer();
    LuminaPauseIdleTimer();

    if (dimBacklight) {
        LuminaApplyBacklightFactor(LuminaTargetBacklightFactor(), 0.22);
    }

    CocxaceLog(@"Lumina", @"info", @"aod_on", @"dimBacklight=%d opacity=%.2f factor=%.2f",
               (int)dimBacklight, (double)LuminaEffectiveOpacity(), (double)LuminaTargetBacklightFactor());
}

static void LuminaDeactivateAOD(BOOL restoreBacklight, NSTimeInterval cooldown) {
    LuminaStopTimer();
    BOOL wasActive = aodActive || (aodWindow && !aodWindow.hidden);
    aodActive = NO;

    if (aodWindow) {
        aodWindow.hidden = YES;
    }
    LuminaResumeIdleTimer(restoreBacklight);

    if (wasActive && restoreBacklight) {
        LuminaApplyBacklightFactor(1.0f, 0.16);
    }
    if (wasActive && cooldown > 0.0) {
        suppressAutoActivateUntil = CACurrentMediaTime() + cooldown;
        CocxaceLog(@"Lumina", @"info", @"aod_off", @"restore=%d cooldown=%.1f", (int)restoreBacklight, cooldown);
    }
}

static void LuminaImmediateUnlockTeardown(NSString *reason) {
    void (^work)(void) = ^{
        @try {
            userRequestedTrueSleep = NO;
            if (aodActive || (aodWindow && !aodWindow.hidden)) {
                LuminaDeactivateAOD(YES, 2.0);
                CocxaceLog(@"Lumina", @"info", @"unlock", @"AOD hidden (%@)", reason ?: @"unlock");
            }
        } @catch (NSException *e) {
        }
    };
    if ([NSThread isMainThread]) work();
    else dispatch_async(dispatch_get_main_queue(), work);
}

static void LuminaDestroy(void) {
    LuminaDeactivateAOD(YES, 0.0);
    LuminaStopTimer();
    if (aodWindow) {
        aodWindow.hidden = YES;
        aodWindow.rootViewController = nil;
    }
    aodWindow = nil;
    aodHostVC = nil;
    aodClock = nil;
    aodDate = nil;
    aodBattery = nil;
    aodHint = nil;
}

#pragma mark - In-place Backlight & Power Button Hooks

static float LuminaFilterBacklightFactor(float factor) {
    if (gInLuminaBacklightCall) return factor;
    if (!LuminaIsEnabled()) {
        if (aodActive) LuminaDeactivateAOD(NO, 0.0);
        return factor;
    }

    NSTimeInterval now = CACurrentMediaTime();

    // Turning screen off (factor == 0)
    if (factor <= 0.01f) {
        if (userRequestedTrueSleep) {
            userRequestedTrueSleep = NO;
            if (aodActive) LuminaDeactivateAOD(NO, 2.5);
            return factor; // Genuine full screen off!
        }
        if (now < suppressAutoActivateUntil) {
            if (aodActive) LuminaDeactivateAOD(NO, 0.0);
            return factor;
        }
        if (!LuminaIsLockedOrLocking()) {
            if (aodActive) LuminaDeactivateAOD(NO, 0.0);
            return factor;
        }
        // Locked & eligible -> hold gentle dimmed backlight with pure-black AOD overlay!
        if (!aodActive) {
            LuminaActivateAOD(NO);
        } else {
            LuminaUpdateFace();
            LuminaPauseIdleTimer();
        }
        return LuminaTargetBacklightFactor();
    }

    // Turning screen fully on (notification, Home press, incoming call, wake)
    if (factor >= 0.55f && aodActive && (now - aodActivatedAt > 0.55)) {
        LuminaDeactivateAOD(NO, 3.0);
    }
    return factor;
}

static void hook_animateBacklight5(id self, SEL _cmd, float factor, double duration, long long source, BOOL silently, id completion) {
    float eff = LuminaFilterBacklightFactor(factor);
    if (orig_animateBacklight5) {
        gInLuminaBacklightCall = YES;
        orig_animateBacklight5(self, _cmd, eff, duration, source, silently, completion);
        gInLuminaBacklightCall = NO;
    }
}

static void hook_animateBacklight4(id self, SEL _cmd, float factor, double duration, long long source, id completion) {
    float eff = LuminaFilterBacklightFactor(factor);
    if (orig_animateBacklight4) {
        gInLuminaBacklightCall = YES;
        orig_animateBacklight4(self, _cmd, eff, duration, source, completion);
        gInLuminaBacklightCall = NO;
    }
}

static void hook_setBacklightFactor(id self, SEL _cmd, float factor, long long source) {
    float eff = LuminaFilterBacklightFactor(factor);
    if (orig_setBacklightFactor) {
        gInLuminaBacklightCall = YES;
        orig_setBacklightFactor(self, _cmd, eff, source);
        gInLuminaBacklightCall = NO;
    }
}

static void hook_lockSinglePress(id self, SEL _cmd) {
    if (aodActive) {
        // User pressed Power while AOD is already displayed -> turn screen 100% off!
        userRequestedTrueSleep = YES;
        suppressAutoActivateUntil = CACurrentMediaTime() + 3.0;
        LuminaDeactivateAOD(NO, 3.0);
        CocxaceLog(@"Lumina", @"info", @"power_sleep", @"Power pressed during AOD -> true screen off");
    }
    if (orig_lockSinglePress) orig_lockSinglePress(self, _cmd);
}

#pragma mark - Lock Screen Lifecycle Hooks

static void hook_setUILocked(id self, SEL _cmd, BOOL locked) {
    if (!locked) {
        LuminaImmediateUnlockTeardown(@"setUILocked:NO");
    }
    if (orig_setUILocked) orig_setUILocked(self, _cmd, locked);
}

static BOOL hook_unlockUIFromSource(id self, SEL _cmd, int source, id options) {
    LuminaImmediateUnlockTeardown(@"unlockUIFromSource");
    if (orig_unlockUIFromSource) return orig_unlockUIFromSource(self, _cmd, source, options);
    return NO;
}

static BOOL hook_finishUIUnlock(id self, SEL _cmd, int source, id options) {
    LuminaImmediateUnlockTeardown(@"finishUIUnlock");
    if (orig_finishUIUnlock) return orig_finishUIUnlock(self, _cmd, source, options);
    return NO;
}

static void LuminaAttachDoubleTap(UIView *view) {
    if (!view) return;
    for (UIGestureRecognizer *g in view.gestureRecognizers) {
        if (LuminaIsMarkedGesture(g)) return;
    }
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:[LuminaTapTarget shared]
                                                                       action:@selector(handleLockScreenDoubleTap:)];
    tap.numberOfTapsRequired = 2;
    tap.numberOfTouchesRequired = 1;
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesEnded = NO;
    tap.delegate = [LuminaTapTarget shared];
    LuminaMarkGesture(tap);
    [view addGestureRecognizer:tap];
}

static void LuminaAttachIfVC(id obj) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (LuminaSafetyDisabled()) return;
            if ([obj isKindOfClass:[UIViewController class]]) {
                LuminaAttachDoubleTap([(UIViewController *)obj view]);
            }
        } @catch (NSException *e) {
        }
    });
}

static void hook_lsWillAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_lsWillAppear) orig_lsWillAppear(self, _cmd, animated);
    LuminaAttachIfVC(self);
}

static void hook_dbWillAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_dbWillAppear) orig_dbWillAppear(self, _cmd, animated);
    LuminaAttachIfVC(self);
}

static void hook_mainPageWillAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_mainPageWillAppear) orig_mainPageWillAppear(self, _cmd, animated);
    LuminaAttachIfVC(self);
}

static void hook_coverSheetWillAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_coverSheetWillAppear) orig_coverSheetWillAppear(self, _cmd, animated);
    LuminaAttachIfVC(self);
}

static void hook_lsWillDisappear(id self, SEL _cmd, BOOL animated) {
    LuminaImmediateUnlockTeardown(@"lockScreenWillDisappear");
    if (orig_lsWillDisappear) orig_lsWillDisappear(self, _cmd, animated);
}

#pragma mark - Darwin Notifications

static void LuminaLockDarwinCallback(CFNotificationCenterRef center, void *observer,
                                     CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    if (!name) return;
    NSString *n = [(__bridge NSString *)name copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if ([n rangeOfString:@"unlockcomplete"].location != NSNotFound ||
                [n rangeOfString:@"lockstate"].location != NSNotFound) {
                if (!LuminaIsDeviceLocked()) {
                    LuminaImmediateUnlockTeardown(@"darwin_unlock");
                }
            }
        } @catch (NSException *e) {
        }
    });
}

static void LuminaPrefsDarwinCallback(CFNotificationCenterRef center, void *observer,
                                      CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            CFPreferencesAppSynchronize(CFSTR("com.cocxace.lumina"));
            NSInteger preset = [LuminaPrefs integerForKey:@"preset" defaultValue:-1];
            if (preset == 0) {
                CFPreferencesSetAppValue(CFSTR("opacity"), (__bridge CFPropertyListRef)@(0.90), CFSTR("com.cocxace.lumina"));
                CFPreferencesSetAppValue(CFSTR("opacityChoice"), (__bridge CFPropertyListRef)@(3), CFSTR("com.cocxace.lumina"));
                CFPreferencesSetAppValue(CFSTR("showDate"), kCFBooleanTrue, CFSTR("com.cocxace.lumina"));
                CFPreferencesAppSynchronize(CFSTR("com.cocxace.lumina"));
            } else if (preset == 1) {
                CFPreferencesSetAppValue(CFSTR("opacity"), (__bridge CFPropertyListRef)@(1.00), CFSTR("com.cocxace.lumina"));
                CFPreferencesSetAppValue(CFSTR("opacityChoice"), (__bridge CFPropertyListRef)@(3), CFSTR("com.cocxace.lumina"));
                CFPreferencesSetAppValue(CFSTR("showDate"), kCFBooleanFalse, CFSTR("com.cocxace.lumina"));
                CFPreferencesAppSynchronize(CFSTR("com.cocxace.lumina"));
            }

            if ([LuminaPrefs boolForKey:@"resetDefaults" defaultValue:NO]) {
                NSDictionary *defs = @{ @"enabled": @(YES), @"opacity": @(0.90),
                                        @"opacityChoice": @(3), @"showDate": @(YES),
                                        @"preset": @(-1), @"luminaDebug": @(NO),
                                        @"safetyDisabled": @(NO) };
                for (NSString *k in defs)
                    CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)defs[k], CFSTR("com.cocxace.lumina"));
                CFPreferencesSetAppValue(CFSTR("resetDefaults"), kCFBooleanFalse, CFSTR("com.cocxace.lumina"));
                CFPreferencesAppSynchronize(CFSTR("com.cocxace.lumina"));
            }

            if (!LuminaIsEnabled()) {
                LuminaDeactivateAOD(YES, 0.0);
                return;
            }
            if (aodActive) {
                LuminaUpdateFace();
                LuminaApplyBacklightFactor(LuminaTargetBacklightFactor(), 0.15);
            }
        } @catch (NSException *e) {
        }
    });
}

__attribute__((constructor)) static void initLumina(void) {
    CocxaceLog(@"Lumina", @"info", @"launch", @"process=%@", [[NSProcessInfo processInfo] processName]);
    @autoreleasepool {
        [LuminaPrefs registerDefaults];

        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        NULL, LuminaPrefsDarwinCallback,
                                        CFSTR("com.cocxace.lumina/reload"), NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);

        NSArray *lockNotifs = @[@"com.apple.springboard.lockstate", @"com.apple.springboard.unlockcomplete"];
        for (NSString *name in lockNotifs) {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            NULL, LuminaLockDarwinCallback,
                                            (__bridge CFStringRef)name, NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
        }

        [[NSNotificationCenter defaultCenter] addObserver:[LuminaTimerStub sharedStub]
                                                 selector:@selector(batteryChanged:)
                                                     name:UIDeviceBatteryLevelDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:[LuminaTimerStub sharedStub]
                                                 selector:@selector(batteryChanged:)
                                                     name:UIDeviceBatteryStateDidChangeNotification
                                                   object:nil];

        // Hook SBBacklightController in-place dim methods (iOS 10-12)
        int blHooks = 0;
        Class blCls = objc_getClass("SBBacklightController");
        if (blCls) {
            Method m5 = class_getInstanceMethod(blCls, sel_registerName("_animateBacklightToFactor:duration:source:silently:completion:"));
            if (m5) {
                orig_animateBacklight5 = (void (*)(id, SEL, float, double, long long, BOOL, id))method_setImplementation(m5, (IMP)hook_animateBacklight5);
                blHooks++;
            }
            Method m4 = class_getInstanceMethod(blCls, sel_registerName("animateBacklightToFactor:duration:source:completion:"));
            if (m4) {
                orig_animateBacklight4 = (void (*)(id, SEL, float, double, long long, id))method_setImplementation(m4, (IMP)hook_animateBacklight4);
                blHooks++;
            }
            Method mf = class_getInstanceMethod(blCls, sel_registerName("setBacklightFactor:source:"));
            if (mf) {
                orig_setBacklightFactor = (void (*)(id, SEL, float, long long))method_setImplementation(mf, (IMP)hook_setBacklightFactor);
                blHooks++;
            }
        }

        // Hook Power single-press so pressing Power while AOD is shown sleeps display completely
        Class lockBtnActs = objc_getClass("SBLockHardwareButtonActions");
        if (lockBtnActs) {
            Method mp = class_getInstanceMethod(lockBtnActs, sel_registerName("performSinglePressAction"));
            if (mp) orig_lockSinglePress = (void (*)(id, SEL))method_setImplementation(mp, (IMP)hook_lockSinglePress);
        }

        // Hook Lock Screen VCs across iOS 10, 11, and 12 for double-tap toggle & teardown
        Class lsBase = objc_getClass("SBLockScreenViewControllerBase");
        if (lsBase) {
            Method m1 = class_getInstanceMethod(lsBase, sel_registerName("viewWillAppear:"));
            if (m1) orig_lsWillAppear = (void (*)(id, SEL, BOOL))method_setImplementation(m1, (IMP)hook_lsWillAppear);
            Method m2 = class_getInstanceMethod(lsBase, sel_registerName("viewWillDisappear:"));
            if (m2) orig_lsWillDisappear = (void (*)(id, SEL, BOOL))method_setImplementation(m2, (IMP)hook_lsWillDisappear);
        }
        Class dbVC = objc_getClass("SBDashBoardViewController");
        if (dbVC) {
            Method m = class_getInstanceMethod(dbVC, sel_registerName("viewWillAppear:"));
            if (m) orig_dbWillAppear = (void (*)(id, SEL, BOOL))method_setImplementation(m, (IMP)hook_dbWillAppear);
        }
        Class mainPage = objc_getClass("SBDashBoardMainPageViewController");
        if (mainPage) {
            Method m = class_getInstanceMethod(mainPage, sel_registerName("viewWillAppear:"));
            if (m) orig_mainPageWillAppear = (void (*)(id, SEL, BOOL))method_setImplementation(m, (IMP)hook_mainPageWillAppear);
        }
        Class coverSheet = objc_getClass("SBCoverSheetPrimarySlidingViewController");
        if (coverSheet) {
            Method m = class_getInstanceMethod(coverSheet, sel_registerName("viewWillAppear:"));
            if (m) orig_coverSheetWillAppear = (void (*)(id, SEL, BOOL))method_setImplementation(m, (IMP)hook_coverSheetWillAppear);
        }

        // Hook SBLockScreenManager unlock methods for instant frame-0 teardown
        Class lsmCls = objc_getClass("SBLockScreenManager");
        if (lsmCls) {
            Method lockM = class_getInstanceMethod(lsmCls, sel_registerName("_setUILocked:"));
            if (lockM) orig_setUILocked = (void (*)(id, SEL, BOOL))method_setImplementation(lockM, (IMP)hook_setUILocked);
            Method unlockM = class_getInstanceMethod(lsmCls, sel_registerName("unlockUIFromSource:withOptions:"));
            if (unlockM) orig_unlockUIFromSource = (BOOL (*)(id, SEL, int, id))method_setImplementation(unlockM, (IMP)hook_unlockUIFromSource);
            Method finishM = class_getInstanceMethod(lsmCls, sel_registerName("_finishUIUnlockFromSource:withOptions:"));
            if (finishM) orig_finishUIUnlock = (BOOL (*)(id, SEL, int, id))method_setImplementation(finishM, (IMP)hook_finishUIUnlock);
        }

        CocxaceLog(@"Lumina", @"info", @"ready", @"Lumina 1.2.9 loaded (backlightHooks=%d)", blHooks);
    }
}

__attribute__((destructor)) static void cleanupLumina(void) {
    @autoreleasepool {
        [[NSNotificationCenter defaultCenter] removeObserver:[LuminaTimerStub sharedStub]];
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { LuminaDestroy(); } @catch (NSException *e) {}
        });
    }
}
