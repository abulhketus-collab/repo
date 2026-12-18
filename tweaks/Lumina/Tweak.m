// Lumina - Always-On-Display styled lock screen for iOS 10-12 (com.cocxace.lumina)
// v1.2.8: lock-screen-only AOD without lag.
//  - AOD never activates on the Home Screen: every activation requires
//    SBLockScreenManager.isUILocked, _setUILocked: hides it instantly on unlock,
//    and the minute tick checks the lock state as a safety net.
//  - Zero alpha animations: the overlay hides/shows in a single frame.
//  - Clock refreshes only when the minute changes (no per-second formatting).
//  - One brightness re-apply after waking the panel instead of several.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreFoundation/CoreFoundation.h>
#import <os/log.h>

#import "LuminaPrefs.h"
#import "CocxaceLog.h"

#define LuminaLog(fmt, ...) \
    do { if ([LuminaPrefs sharedPrefs].debugEnabled) \
        NSLog(@"[Lumina] %s: " fmt, __PRETTY_FUNCTION__, ##__VA_ARGS__); } while (0)

#define kLuminaAODBrightness        0.20f
#define kLuminaGestureTag           0xC0CACE1
#define kLuminaActivationDelay      0.45
#define kLuminaSelfWakeGuard        3.0
#define kLuminaDeactivateCooldown   2.0

static char kLuminaGestureAssocKey;

static void LuminaMarkGesture(UIGestureRecognizer *g) {
    objc_setAssociatedObject(g, &kLuminaGestureAssocKey, @(kLuminaGestureTag), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL LuminaIsMarkedGesture(UIGestureRecognizer *g) {
    id v = objc_getAssociatedObject(g, &kLuminaGestureAssocKey);
    return [v isKindOfClass:[NSNumber class]] && [v integerValue] == kLuminaGestureTag;
}

#pragma mark - AOD state

static UIWindow *aodWindow = nil;
static UILabel *aodClock = nil;
static UILabel *aodDate = nil;
static NSTimer *aodTimer = nil;
static BOOL aodActive = NO;
static BOOL screenBlanked = NO;
static BOOL idleSleepPrevented = NO;
static BOOL pendingActivation = NO;
static NSUInteger activationGeneration = 0;
static NSTimeInterval suppressSelfWakeUntil = 0.0;
static NSTimeInterval suppressAutoActivateUntil = 0.0;
static NSTimeInterval aodActivatedAt = 0.0;
static CGFloat aodSavedBrightness = -1.0;
static NSDateFormatter *gClockFormatter = nil;
static NSDateFormatter *gDateFormatter = nil;

static void LuminaUpdateFace(void);
static void LuminaTick(void);
static void LuminaActivateAOD(BOOL wakeScreen);
static void LuminaDeactivateAOD(BOOL allowSleep);
static void LuminaPrepareWindow(void);
static BOOL LuminaIsDeviceLocked(void);
static BOOL LuminaIsEnabled(void);

#pragma mark - Timer target / double-tap target

@interface LuminaTimerStub : NSObject
+ (instancetype)sharedStub;
- (void)theTick;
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
        dispatch_async(dispatch_get_main_queue(), ^{
            LuminaTick();
        });
        return;
    }
    LuminaTick();
}

@end

@interface LuminaTapTarget : NSObject
+ (instancetype)shared;
- (void)handleDoubleTap:(UITapGestureRecognizer *)recognizer;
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

- (void)handleDoubleTap:(UITapGestureRecognizer *)recognizer {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (aodActive) {
                LuminaDeactivateAOD(YES);
                CocxaceLog(@"Lumina", @"info", @"double_tap", @"AOD hidden after double tap");
                return;
            }
            if (!LuminaIsEnabled()) return;
            if (!LuminaIsDeviceLocked()) return; // never on the Home Screen
            LuminaActivateAOD(NO);
            CocxaceLog(@"Lumina", @"info", @"double_tap", @"AOD shown after double tap");
        } @catch (NSException *e) {
            CocxaceLog(@"Lumina", @"error", @"exception", @"%@", e);
        }
    });
}

@end

#pragma mark - Prefs / lock / backlight helpers

static BOOL LuminaSafetyDisabled(void) {
    BOOL off = NO;
    CFTypeRef v = CFPreferencesCopyAppValue(CFSTR("safetyDisabled"), CFSTR("com.cocxace.lumina"));
    if (v) {
        if (CFGetTypeID(v) == CFBooleanGetTypeID()) off = CFBooleanGetValue((CFBooleanRef)v);
        CFRelease(v);
    }
    return off;
}

static BOOL LuminaIsEnabled(void) {
    if (LuminaSafetyDisabled()) return NO;
    return [LuminaPrefs boolForKey:@"enabled" defaultValue:YES];
}

// SBLockScreenManager: isUILocked (iOS 10-12) is the only authoritative lock
// state. Returns NO when the class or selector is unavailable so we fail
// safe: no lock confirmation = no AOD over the Home Screen.
static BOOL LuminaIsDeviceLocked(void) {
    @try {
        Class mgrClass = objc_getClass("SBLockScreenManager");
        if (!mgrClass) return NO;
        SEL sharedSel = sel_registerName("sharedInstance");
        if (![mgrClass respondsToSelector:sharedSel]) return NO;
        id mgr = ((id (*)(id, SEL))objc_msgSend)((id)mgrClass, sharedSel);
        if (!mgr) return NO;
        SEL lockedSel = sel_registerName("isUILocked");
        if ([mgr respondsToSelector:lockedSel]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(mgr, lockedSel);
        }
        // Newer/older fallbacks: require both the active and visible lock UI.
        SEL activeSel = sel_registerName("isLockScreenActive");
        SEL visibleSel = sel_registerName("isLockScreenVisible");
        if ([mgr respondsToSelector:activeSel] && [mgr respondsToSelector:visibleSel]) {
            BOOL active = ((BOOL (*)(id, SEL))objc_msgSend)(mgr, activeSel);
            BOOL visible = ((BOOL (*)(id, SEL))objc_msgSend)(mgr, visibleSel);
            return active && visible;
        }
    } @catch (NSException *e) {
    }
    return NO;
}

static id LuminaBacklightController(void) {
    Class bc = objc_getClass("SBBacklightController");
    if (!bc) return nil;
    SEL sharedSel = sel_registerName("sharedInstance");
    if (![bc respondsToSelector:sharedSel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)((id)bc, sharedSel);
}

static BOOL LuminaScreenIsOn(void) {
    @try {
        id ctrl = LuminaBacklightController();
        if (!ctrl) return NO;
        SEL sel = sel_registerName("screenIsOn");
        if ([ctrl respondsToSelector:sel]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(ctrl, sel);
        }
    } @catch (NSException *e) {
    }
    // Unknown: rely on the notification-derived screenBlanked flag.
    return NO;
}

static void LuminaWakeScreen(void) {
    @try {
        id ctrl = LuminaBacklightController();
        if (!ctrl) return;
        SEL turnOn = sel_registerName("turnOnScreenFullyWithBacklightSource:");
        if ([ctrl respondsToSelector:turnOn]) {
            ((void (*)(id, SEL, long long))objc_msgSend)(ctrl, turnOn, 0LL);
        } else {
            SEL legacy = sel_registerName("turnOnBacklight");
            if ([ctrl respondsToSelector:legacy]) {
                ((void (*)(id, SEL))objc_msgSend)(ctrl, legacy);
            }
        }
    } @catch (NSException *e) {
        CocxaceLog(@"Lumina", @"error", @"exception", @"%@", e);
    }
}

static void LuminaPreventSleep(void) {
    @try {
        id ctrl = LuminaBacklightController();
        SEL sel = sel_registerName("preventIdleSleep");
        if (ctrl && [ctrl respondsToSelector:sel]) {
            ((void (*)(id, SEL))objc_msgSend)(ctrl, sel);
            idleSleepPrevented = YES;
        }
    } @catch (NSException *e) {
    }
}

static void LuminaAllowSleep(void) {
    @try {
        id ctrl = LuminaBacklightController();
        SEL sel = sel_registerName("allowIdleSleep");
        if (ctrl && [ctrl respondsToSelector:sel]) {
            ((void (*)(id, SEL))objc_msgSend)(ctrl, sel);
        }
    } @catch (NSException *e) {
    }
    idleSleepPrevented = NO;
}

#pragma mark - AOD rendering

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
        if (!aodClock) return;
        LuminaPrepareFormatters();
        NSDate *now = [NSDate date];
        NSString *clockText = [gClockFormatter stringFromDate:now];
        if (![aodClock.text isEqualToString:clockText]) {
            aodClock.text = clockText;
        }
        BOOL showDate = [LuminaPrefs boolForKey:@"showDate" defaultValue:YES];
        if (aodDate) {
            if (aodDate.alpha != (showDate ? 1.0 : 0.0)) {
                aodDate.alpha = showDate ? 1.0 : 0.0;
            }
            if (showDate) {
                NSString *dateText = [gDateFormatter stringFromDate:now];
                if (![aodDate.text isEqualToString:dateText]) {
                    aodDate.text = dateText;
                }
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

    UIWindow *win = [[UIWindow alloc] initWithFrame:bounds];
    win.windowLevel = UIWindowLevelAlert - 1.0;
    win.backgroundColor = [UIColor blackColor];
    win.alpha = 0.0;
    win.hidden = YES;
    win.userInteractionEnabled = YES;
    win.opaque = YES;
    win.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    CGFloat W = bounds.size.width;
    CGFloat H = bounds.size.height;

    aodClock = [[UILabel alloc] initWithFrame:CGRectMake(0, H * 0.30, W, 90)];
    aodClock.textColor = [UIColor whiteColor];
    aodClock.font = [UIFont systemFontOfSize:62.0 weight:UIFontWeightUltraLight];
    aodClock.textAlignment = NSTextAlignmentCenter;
    aodClock.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    aodClock.userInteractionEnabled = NO;
    [win addSubview:aodClock];

    aodDate = [[UILabel alloc] initWithFrame:CGRectMake(0, H * 0.30 + 96.0, W, 24)];
    aodDate.textColor = [UIColor colorWithWhite:1.0 alpha:0.75];
    aodDate.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    aodDate.textAlignment = NSTextAlignmentCenter;
    aodDate.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    aodDate.userInteractionEnabled = NO;
    [win addSubview:aodDate];

    // Double-tap on the AOD overlay hides it.
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:[LuminaTapTarget shared]
                                                                       action:@selector(handleDoubleTap:)];
    tap.numberOfTapsRequired = 2;
    tap.numberOfTouchesRequired = 1;
    LuminaMarkGesture(tap);
    [win addGestureRecognizer:tap];

    aodWindow = win;
}

static void LuminaStartTimer(void) {
    if (aodTimer) return;
    // Fire on the next minute boundary, then every 60 s. No per-second wakeups.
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
    // Hard safety net: if the device is no longer locked (unlocked via Touch ID
    // or passcode while the overlay was up), hide immediately. AOD must never
    // stay on top of the Home Screen.
    if (!LuminaIsDeviceLocked()) {
        LuminaDeactivateAOD(YES);
        CocxaceLog(@"Lumina", @"info", @"unlock", @"AOD hidden (lock state changed)");
        return;
    }
    LuminaUpdateFace();
}

#pragma mark - AOD activation / deactivation

static void LuminaActivateAOD(BOOL wakeScreen) {
    if (aodActive) return;
    if (!LuminaIsEnabled()) return;
    // AOD is lock-screen only. Refuse to show anything while unlocked.
    if (!LuminaIsDeviceLocked()) {
        CocxaceLog(@"Lumina", @"info", @"aod_skip", @"not locked");
        return;
    }

    pendingActivation = NO;
    activationGeneration++;
    aodActive = YES;
    aodActivatedAt = CACurrentMediaTime();
    screenBlanked = NO;

    LuminaPrepareWindow();
    CGRect bounds = [UIScreen mainScreen].bounds;
    if (bounds.size.width > 0.0 && bounds.size.height > 0.0) {
        aodWindow.frame = bounds;
    }
    if (aodSavedBrightness < 0.0) {
        aodSavedBrightness = [UIScreen mainScreen].brightness;
    }

    LuminaUpdateFace();

    // Lock-screen only: refuse to put any overlay over an unlocked UI.
    if (!LuminaIsDeviceLocked()) {
        aodActive = NO;
        aodSavedBrightness = -1.0;
        CocxaceLog(@"Lumina", @"info", @"aod_skip", @"not locked at activation");
        return;
    }

    aodWindow.hidden = NO;
    aodWindow.alpha = (CGFloat)[LuminaPrefs floatForKey:@"opacity" defaultValue:0.90f];
    LuminaStartTimer();
    LuminaPreventSleep();

    if (wakeScreen) {
        suppressSelfWakeUntil = CACurrentMediaTime() + kLuminaSelfWakeGuard;
        // Pre-dim so turning the panel on is not a bright flash.
        [UIScreen mainScreen].brightness = kLuminaAODBrightness;
        LuminaWakeScreen();
        NSUInteger gen = activationGeneration;
        // Re-apply the dim level once after the panel is actually on.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!aodActive || gen != activationGeneration) return;
            [UIScreen mainScreen].brightness = kLuminaAODBrightness;
        });
    } else {
        [UIScreen mainScreen].brightness = kLuminaAODBrightness;
    }

    CocxaceLog(@"Lumina", @"info", @"aod_on", @"wake=%d opacity=%.2f savedBrightness=%.2f", (int)wakeScreen, (double)aodWindow.alpha, (double)(aodSavedBrightness >= 0.0 ? aodSavedBrightness : -1.0));
}

static void LuminaDeactivateAOD(BOOL allowSleep) {
    pendingActivation = NO;
    activationGeneration++;
    LuminaStopTimer();

    BOOL wasActive = aodActive || (aodWindow && !aodWindow.hidden);
    aodActive = NO;

    // Hide in a single frame: no full-screen alpha animation on the A7 GPU.
    if (aodWindow) {
        aodWindow.hidden = YES;
        aodWindow.alpha = 0.0;
    }

    if (aodSavedBrightness >= 0.0) {
        [UIScreen mainScreen].brightness = aodSavedBrightness;
        aodSavedBrightness = -1.0;
    }
    if (idleSleepPrevented) {
        LuminaAllowSleep();
    }
    if (wasActive) {
        suppressAutoActivateUntil = CACurrentMediaTime() + kLuminaDeactivateCooldown;
        CocxaceLog(@"Lumina", @"info", @"aod_off", @"allowSleep=%d", (int)allowSleep);
    }
}

static void LuminaScheduleActivation(void) {
    if (aodActive || pendingActivation) return;
    pendingActivation = YES;
    NSUInteger gen = ++activationGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kLuminaActivationDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (gen != activationGeneration) return;
        pendingActivation = NO;
        if (aodActive) return;
        if (!screenBlanked) return;
        if (!LuminaIsEnabled()) return;
        if (CACurrentMediaTime() < suppressAutoActivateUntil) return;
        if (!LuminaIsDeviceLocked()) {
            CocxaceLog(@"Lumina", @"info", @"aod_skip", @"blanked while unlocked");
            return;
        }
        if (LuminaScreenIsOn()) return; // someone already woke the screen
        LuminaActivateAOD(YES);
    });
}

static void LuminaDestroy(void) {
    LuminaDeactivateAOD(YES);
    LuminaStopTimer();
    if (aodWindow) {
        aodWindow.hidden = YES;
        aodWindow.alpha = 0.0;
    }
    aodWindow = nil;
    aodClock = nil;
    aodDate = nil;
    LuminaLog(@"destroy");
}

#pragma mark - Hooks

static void (*orig_viewWillAppear)(id self, SEL _cmd, BOOL animated);
static void (*orig_viewWillDisappear)(id self, SEL _cmd, BOOL animated);
static void (*orig_setUILocked)(id self, SEL _cmd, BOOL locked);

static void hook_setUILocked(id self, SEL _cmd, BOOL locked) {
    if (orig_setUILocked) orig_setUILocked(self, _cmd, locked);
    if (!locked) {
        // Unlock started: tear the AOD down immediately, without waiting for
        // notifications or the minute tick, so it can never sit on the Home Screen.
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                if (aodActive || pendingActivation || (aodWindow && !aodWindow.hidden)) {
                    pendingActivation = NO;
                    activationGeneration++;
                    LuminaDeactivateAOD(YES);
                    CocxaceLog(@"Lumina", @"info", @"unlock", @"AOD hidden (setUILocked:NO)");
                }
            } @catch (NSException *e) {
            }
        });
    }
}

static void LuminaAttachDoubleTap(UIView *view) {
    if (!view) return;
    for (UIGestureRecognizer *g in view.gestureRecognizers) {
        if (LuminaIsMarkedGesture(g)) return;
    }
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:[LuminaTapTarget shared]
                                                                       action:@selector(handleDoubleTap:)];
    tap.numberOfTapsRequired = 2;
    tap.numberOfTouchesRequired = 1;
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesEnded = NO;
    LuminaMarkGesture(tap);
    [view addGestureRecognizer:tap];
    CocxaceLog(@"Lumina", @"info", @"double_tap_hook", @"gesture attached to lock screen");
}

static void hook_viewWillAppear(id self, SEL _cmd, BOOL animated) {
    if (orig_viewWillAppear) ((void (*)(id, SEL, BOOL))orig_viewWillAppear)(self, _cmd, animated);
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (LuminaSafetyDisabled()) return;
            if ([self isKindOfClass:[UIViewController class]]) {
                LuminaAttachDoubleTap([(UIViewController *)self view]);
            }
        } @catch (NSException *e) {
            CocxaceLog(@"Lumina", @"error", @"exception", @"%@", e);
        }
    });
}

static void hook_viewWillDisappear(id self, SEL _cmd, BOOL animated) {
    if (orig_viewWillDisappear) ((void (*)(id, SEL, BOOL))orig_viewWillDisappear)(self, _cmd, animated);
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (aodActive) {
                LuminaDeactivateAOD(YES);
            } else {
                pendingActivation = NO;
                activationGeneration++;
            }
        } @catch (NSException *e) {
        }
    });
}

#pragma mark - Lock / screen state triggers

static void LuminaScreenCallback(CFNotificationCenterRef center, void *observer,
                                 CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    if (!name) return;
    NSString *n = [(__bridge NSString *)name copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            NSTimeInterval now = CACurrentMediaTime();

            if ([n rangeOfString:@"hasBlankedScreen"].location != NSNotFound) {
                if (aodActive) {
                    // Could be the panel blanking after a power press, or a
                    // transient echo of our own wake. Check the real backlight
                    // state shortly after instead of trusting the notification.
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        if (!aodActive) return;
                        if (LuminaScreenIsOn()) {
                            screenBlanked = NO; // our own wake echo; keep AOD
                            return;
                        }
                        screenBlanked = YES;
                        LuminaDeactivateAOD(YES);
                        CocxaceLog(@"Lumina", @"info", @"screen_off", @"AOD dismissed");
                    });
                    return;
                }
                screenBlanked = YES;
                if (!LuminaIsEnabled()) return;
                if (now < suppressAutoActivateUntil) return;
                LuminaScheduleActivation();
                return;
            }

            if ([n rangeOfString:@"hasUnblankedScreen"].location != NSNotFound) {
                screenBlanked = NO;
                if (aodActive) {
                    if (now < suppressSelfWakeUntil) return; // our own wake
                    LuminaDeactivateAOD(YES);
                    CocxaceLog(@"Lumina", @"info", @"screen_on", @"AOD hidden");
                    return;
                }
                // External wake before the deferred activation check ran.
                pendingActivation = NO;
                activationGeneration++;
                return;
            }

            if ([n rangeOfString:@"lockstate"].location != NSNotFound ||
                [n rangeOfString:@"unlockcomplete"].location != NSNotFound ||
                [n rangeOfString:@"lockcomplete"].location != NSNotFound) {
                // Only react to UNLOCK transitions; locking is handled by screen-off.
                if (!LuminaIsDeviceLocked()) {
                    screenBlanked = NO;
                    if (aodActive) {
                        LuminaDeactivateAOD(YES);
                        CocxaceLog(@"Lumina", @"info", @"unlock", @"AOD hidden");
                    } else {
                        pendingActivation = NO;
                        activationGeneration++;
                    }
                }
                return;
            }
        } @catch (NSException *e) {
            CocxaceLog(@"Lumina", @"error", @"exception", @"%@", e);
        }
    });
}

#pragma mark - Prefs reload

static void LuminaDarwinCallback(CFNotificationCenterRef center, void *observer,
                                 CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            // Preset expansion + reset handling
            NSInteger preset = -1;
            CFTypeRef pr = CFPreferencesCopyAppValue(CFSTR("preset"), CFSTR("com.cocxace.lumina"));
            if (pr) {
                if (CFGetTypeID(pr) == CFNumberGetTypeID())
                    CFNumberGetValue((CFNumberRef)pr, kCFNumberNSIntegerType, &preset);
                CFRelease(pr);
            }
            if (preset == 0) {   // Classic AOD
                CFPreferencesSetAppValue(CFSTR("opacity"), (__bridge CFPropertyListRef)@(0.90), CFSTR("com.cocxace.lumina"));
                CFPreferencesSetAppValue(CFSTR("opacityChoice"), (__bridge CFPropertyListRef)@(3), CFSTR("com.cocxace.lumina"));
                CFPreferencesSetAppValue(CFSTR("showDate"), kCFBooleanTrue, CFSTR("com.cocxace.lumina"));
                CFPreferencesAppSynchronize(CFSTR("com.cocxace.lumina"));
            } else if (preset == 1) {  // Deep Dim
                CFPreferencesSetAppValue(CFSTR("opacity"), (__bridge CFPropertyListRef)@(0.97), CFSTR("com.cocxace.lumina"));
                CFPreferencesSetAppValue(CFSTR("opacityChoice"), (__bridge CFPropertyListRef)@(3), CFSTR("com.cocxace.lumina"));
                CFPreferencesSetAppValue(CFSTR("showDate"), kCFBooleanFalse, CFSTR("com.cocxace.lumina"));
                CFPreferencesAppSynchronize(CFSTR("com.cocxace.lumina"));
            }

            CFTypeRef rst = CFPreferencesCopyAppValue(CFSTR("resetDefaults"), CFSTR("com.cocxace.lumina"));
            BOOL doReset = NO;
            if (rst) {
                if (CFGetTypeID(rst) == CFBooleanGetTypeID()) doReset = CFBooleanGetValue((CFBooleanRef)rst);
                CFRelease(rst);
            }
            if (doReset) {
                NSDictionary *defs = @{ @"enabled": @(YES), @"opacity": @(0.90),
                                        @"opacityChoice": @(3), @"showDate": @(YES),
                                        @"preset": @(-1), @"luminaDebug": @(NO) };
                for (NSString *k in defs)
                    CFPreferencesSetAppValue((CFStringRef)k, (__bridge CFTypeRef)defs[k], CFSTR("com.cocxace.lumina"));
                CFPreferencesSetAppValue(CFSTR("resetDefaults"), kCFBooleanFalse, CFSTR("com.cocxace.lumina"));
                CFPreferencesAppSynchronize(CFSTR("com.cocxace.lumina"));
                NSLog(@"[CocxaceTweak] Lumina defaults restored");
            }

            if (!LuminaIsEnabled()) {
                LuminaDeactivateAOD(YES);
                return;
            }
            if (aodActive && aodWindow && !aodWindow.hidden) {
                LuminaUpdateFace();
                aodWindow.alpha = (CGFloat)[LuminaPrefs floatForKey:@"opacity" defaultValue:0.90f];
            }
        } @catch (NSException *e) {
        }
    });
}

__attribute__((constructor)) static void initLumina() {
    CocxaceLog(@"Lumina", @"info", @"launch", @"process=%@", [[NSProcessInfo processInfo] processName]);
    @autoreleasepool {
        NSLog(@"[CocxaceTweak] Lumina 1.2.8 loaded");

        [LuminaPrefs registerDefaults];

        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        NULL,
                                        LuminaDarwinCallback,
                                        CFSTR("com.cocxace.lumina/reload"),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);

        // AOD follows the real lock + screen state.
        NSArray *screenNotifications = @[@"com.apple.springboard.hasBlankedScreen",
                                         @"com.apple.springboard.hasUnblankedScreen",
                                         @"com.apple.springboard.lockstate",
                                         @"com.apple.springboard.lockcomplete",
                                         @"com.apple.springboard.unlockcomplete"];
        for (NSString *name in screenNotifications) {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            NULL,
                                            LuminaScreenCallback,
                                            (__bridge CFStringRef)name,
                                            NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
        }

        Class cls = objc_getClass("SBLockScreenViewControllerBase");
        if (cls) {
            Method m1 = class_getInstanceMethod(cls, sel_registerName("viewWillAppear:"));
            if (m1) {
                orig_viewWillAppear = (void (*)(id, SEL, BOOL))method_getImplementation(m1);
                method_setImplementation(m1, (IMP)hook_viewWillAppear);
                NSLog(@"[CocxaceTweak] Lumina appear hook installed");
            }
            Method m2 = class_getInstanceMethod(cls, sel_registerName("viewWillDisappear:"));
            if (m2) {
                orig_viewWillDisappear = (void (*)(id, SEL, BOOL))method_getImplementation(m2);
                method_setImplementation(m2, (IMP)hook_viewWillDisappear);
            }
        } else {
            NSLog(@"[Tweak Error] Lumina: SBLockScreenViewControllerBase not found");
            CocxaceLog(@"Lumina", @"error", @"nslog", @"[Tweak Error] Lumina: SBLockScreenViewControllerBase not found");
        }

        // Instant teardown the moment the UI unlocks, before the unlock
        // animation can reveal the Home Screen underneath the overlay.
        Class lsmCls = objc_getClass("SBLockScreenManager");
        if (lsmCls) {
            Method lockMethod = class_getInstanceMethod(lsmCls, sel_registerName("_setUILocked:"));
            if (lockMethod) {
                orig_setUILocked = (void (*)(id, SEL, BOOL))method_getImplementation(lockMethod);
                method_setImplementation(lockMethod, (IMP)hook_setUILocked);
                NSLog(@"[CocxaceTweak] Lumina lock-state hook installed");
            }
        }
    }
}

// Destructor: clean up AOD window on respring
__attribute__((destructor)) static void cleanupLumina(void) {
    @autoreleasepool {
        NSLog(@"[CocxaceTweak] Lumina destructor — cleaning up AOD window");
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                LuminaDestroy();
            } @catch (NSException *e) {
            }
        });
    }
}
