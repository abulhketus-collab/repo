// Lumina — Always-On-Display styled lock screen for iOS 10-12 (com.cocxace.lumina)
// v1.2.6: AOD activates when the screen blanks (power button / auto-lock) and on
// double-tap on the lock screen, not on passcode entry. Wakes the panel at low
// brightness through SBBacklightController (runtime-guarded) and restores
// brightness / idle sleep on wake or unlock.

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

#define kLuminaAODBrightness 0.20f
#define kLuminaGestureTag    0xC0CACE1

static char kLuminaGestureAssocKey;

static void LuminaMarkGesture(UIGestureRecognizer *g) {
    objc_setAssociatedObject(g, &kLuminaGestureAssocKey, @(kLuminaGestureTag), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL LuminaIsMarkedGesture(UIGestureRecognizer *g) {
    id v = objc_getAssociatedObject(g, &kLuminaGestureAssocKey);
    return [v isKindOfClass:[NSNumber class]] && [v integerValue] == kLuminaGestureTag;
}

#pragma mark - AOD window state

static UIWindow *aodWindow = nil;
static UILabel *aodClock = nil;
static UILabel *aodDate = nil;
static NSTimer *aodTimer = nil;
static BOOL aodActive = NO;
static NSTimeInterval aodActivatedAt = 0.0;
static CGFloat aodSavedBrightness = -1.0;

static void LuminaUpdateFace(void);
static void LuminaFade(double alpha, double duration);
static void LuminaShowAOD(void);
static void LuminaHideAOD(void);
static void LuminaActivateAOD(BOOL wakeScreen);
static void LuminaDeactivateAOD(BOOL allowSleep);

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
    dispatch_async(dispatch_get_main_queue(), ^{
        LuminaUpdateFace();
    });
}

@end

#pragma mark - Double-tap target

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
            if (![LuminaPrefs boolForKey:@"enabled" defaultValue:YES]) return;
            if (aodActive) {
                LuminaDeactivateAOD(YES);
                CocxaceLog(@"Lumina", @"info", @"double_tap", @"AOD hidden after double tap");
            } else {
                LuminaActivateAOD(NO);
                CocxaceLog(@"Lumina", @"info", @"double_tap", @"AOD shown after double tap");
            }
        } @catch (NSException *e) {
            CocxaceLog(@"Lumina", @"error", @"exception", @"%@", e);
        }
    });
}

@end

#pragma mark - AOD rendering

static void LuminaUpdateFace(void) {
    @try {
        NSDateFormatter *clock = [[NSDateFormatter alloc] init];
        [clock setDateFormat:@"HH:mm"];
        aodClock.text = [clock stringFromDate:[NSDate date]];

        NSDateFormatter *date = [[NSDateFormatter alloc] init];
        [date setDateFormat:@"EEE, d MMM"];
        aodDate.text = [date stringFromDate:[NSDate date]];
    } @catch (NSException *e) {}
}

static void LuminaFade(double alpha, double duration) {
    if (!aodWindow) return;
    [UIView animateWithDuration:duration animations:^{
        aodWindow.alpha = alpha;
        aodDate.alpha = [LuminaPrefs boolForKey:@"showDate" defaultValue:YES] ? 1.0 : 0.0;
    }];
}

#pragma mark - Backlight / idle helpers (private, runtime-guarded)

static id LuminaBacklightController(void) {
    Class bc = objc_getClass("SBBacklightController");
    if (!bc) return nil;
    if (![bc respondsToSelector:@selector(sharedInstance)]) return nil;
    return [bc performSelector:@selector(sharedInstance)];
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
            if ([ctrl respondsToSelector:legacy])
                ((void (*)(id, SEL))objc_msgSend)(ctrl, legacy);
        }
        CocxaceLog(@"Lumina", @"info", @"wake", @"screen woken for AOD");
    } @catch (NSException *e) {
        CocxaceLog(@"Lumina", @"error", @"exception", @"%@", e);
    }
}

static void LuminaPreventSleep(void) {
    @try {
        id ctrl = LuminaBacklightController();
        SEL sel = sel_registerName("preventIdleSleep");
        if (ctrl && [ctrl respondsToSelector:sel])
            ((void (*)(id, SEL))objc_msgSend)(ctrl, sel);
    } @catch (NSException *e) {}
}

static void LuminaAllowSleep(void) {
    @try {
        id ctrl = LuminaBacklightController();
        SEL sel = sel_registerName("allowIdleSleep");
        if (ctrl && [ctrl respondsToSelector:sel])
            ((void (*)(id, SEL))objc_msgSend)(ctrl, sel);
    } @catch (NSException *e) {}
}

#pragma mark - AOD show / hide

static void LuminaShowAOD(void) {
    if (aodWindow) return;
    if (![LuminaPrefs boolForKey:@"enabled" defaultValue:YES]) return;

    aodWindow = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    aodWindow.windowLevel = 2000.f;
    aodWindow.backgroundColor = [UIColor blackColor];
    aodWindow.alpha = 0.0;
    aodWindow.userInteractionEnabled = YES;
    aodWindow.rootViewController = [[UIViewController alloc] init];
    aodWindow.hidden = NO;
    [aodWindow makeKeyAndVisible];

    CGFloat W = [UIScreen mainScreen].bounds.size.width;
    CGFloat H = [UIScreen mainScreen].bounds.size.height;

    aodClock = [[UILabel alloc] initWithFrame:CGRectMake(0, H * 0.30, W, 90)];
    aodClock.textColor = [UIColor whiteColor];
    aodClock.font = [UIFont systemFontOfSize:62.0 weight:UIFontWeightUltraLight];
    aodClock.textAlignment = NSTextAlignmentCenter;
    aodClock.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    [aodWindow addSubview:aodClock];

    aodDate = [[UILabel alloc] initWithFrame:CGRectMake(0, H * 0.30 + 96.0, W, 24)];
    aodDate.textColor = [UIColor colorWithWhite:1.0 alpha:0.75];
    aodDate.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    aodDate.textAlignment = NSTextAlignmentCenter;
    aodDate.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin;
    [aodWindow addSubview:aodDate];

    // Double-tap on the AOD overlay hides it.
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:[LuminaTapTarget shared]
                                                                        action:@selector(handleDoubleTap:)];
    tap.numberOfTapsRequired = 2;
    tap.numberOfTouchesRequired = 1;
    LuminaMarkGesture(tap);
    [aodWindow addGestureRecognizer:tap];

    LuminaUpdateFace();

    aodTimer = [NSTimer timerWithTimeInterval:1.0
                                      target:[LuminaTimerStub sharedStub]
                                    selector:@selector(theTick)
                                    userInfo:nil
                                     repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:aodTimer forMode:NSRunLoopCommonModes];

    LuminaFade([LuminaPrefs floatForKey:@"opacity" defaultValue:0.90f], 0.5);
}

static void LuminaHideAOD(void) {
    if (!aodWindow) return;
    [aodTimer invalidate];
    aodTimer = nil;
    aodWindow.hidden = YES;
    aodWindow.rootViewController = nil;
    aodWindow = nil;
    aodClock = nil;
    aodDate = nil;
}

static void LuminaActivateAOD(BOOL wakeScreen) {
    if (aodActive || aodWindow) return;
    if (![LuminaPrefs boolForKey:@"enabled" defaultValue:YES]) return;

    aodActive = YES;
    aodActivatedAt = CACurrentMediaTime();
    if (aodSavedBrightness < 0.0) aodSavedBrightness = [UIScreen mainScreen].brightness;

    LuminaShowAOD();
    LuminaPreventSleep();

    if (wakeScreen) {
        LuminaWakeScreen();
        // The panel needs a moment to come back after blanking; re-apply the
        // dim level once the backlight is actually on.
        [UIScreen mainScreen].brightness = kLuminaAODBrightness;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (aodActive) [UIScreen mainScreen].brightness = kLuminaAODBrightness;
        });
    } else {
        [UIScreen mainScreen].brightness = kLuminaAODBrightness;
    }
    CocxaceLog(@"Lumina", @"info", @"aod_on", @"wake=%d", (int)wakeScreen);
}

static void LuminaDeactivateAOD(BOOL allowSleep) {
    BOOL wasActive = aodActive || aodWindow != nil;
    aodActive = NO;
    LuminaHideAOD();
    if (aodSavedBrightness >= 0.0) {
        [UIScreen mainScreen].brightness = aodSavedBrightness;
        aodSavedBrightness = -1.0;
    }
    if (allowSleep) LuminaAllowSleep();
    if (wasActive) CocxaceLog(@"Lumina", @"info", @"aod_off", @"allowSleep=%d", (int)allowSleep);
}

static void LuminaDestroy(void) {
    LuminaDeactivateAOD(YES);
    LuminaLog(@"destroy");
}

#pragma mark - Hooks

static void (*orig_viewWillAppear)(id self, SEL _cmd, BOOL animated);
static void (*orig_viewWillDisappear)(id self, SEL _cmd, BOOL animated);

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
            CFTypeRef sf = CFPreferencesCopyAppValue(CFSTR("safetyDisabled"), CFSTR("com.cocxace.lumina"));
            BOOL off = sf && CFGetTypeID(sf) == CFBooleanGetTypeID() && CFBooleanGetValue((CFBooleanRef)sf);
            if (sf) CFRelease(sf);
            if (off) return;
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
            if (aodActive) LuminaDeactivateAOD(YES);
        } @catch (NSException *e) {}
    });
}

#pragma mark - Lock / screen state triggers

static void LuminaScreenCallback(CFNotificationCenterRef center, void *observer,
                                 CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    NSString *n = (__bridge NSString *)name;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            NSTimeInterval now = CACurrentMediaTime();
            BOOL enabled = [LuminaPrefs boolForKey:@"enabled" defaultValue:YES];

            if ([n rangeOfString:@"hasBlankedScreen"].location != NSNotFound) {
                if (aodActive) {
                    // Our own wake can transiently re-post blank; ignore that.
                    if (now - aodActivatedAt < 1.5) return;
                    // User pressed power while AOD was on: really turn off.
                    LuminaDeactivateAOD(YES);
                    CocxaceLog(@"Lumina", @"info", @"screen_off", @"AOD dismissed");
                    return;
                }
                if (enabled) {
                    CocxaceLog(@"Lumina", @"info", @"screen_off", @"AOD requested");
                    LuminaActivateAOD(YES);
                }
                return;
            }

            if ([n rangeOfString:@"hasUnblankedScreen"].location != NSNotFound) {
                if (aodActive) {
                    if (now - aodActivatedAt < 2.0) return; // our own wake
                    LuminaDeactivateAOD(YES);
                    CocxaceLog(@"Lumina", @"info", @"screen_on", @"AOD hidden");
                }
                return;
            }

            if ([n rangeOfString:@"unlockcomplete"].location != NSNotFound) {
                if (aodActive) {
                    LuminaDeactivateAOD(YES);
                    CocxaceLog(@"Lumina", @"info", @"unlock", @"AOD hidden");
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
            // v1.2.3: preset expansion + reset handling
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

            if (![LuminaPrefs boolForKey:@"enabled" defaultValue:YES]) {
                LuminaDeactivateAOD(YES);
                return;
            }
            if (aodWindow && aodWindow.alpha > 0.0) {
                LuminaUpdateFace();
                LuminaFade([LuminaPrefs floatForKey:@"opacity" defaultValue:0.90f], 0.3);
            }
        } @catch (NSException *e) {}
    });
}

__attribute__((constructor)) static void initLumina() {
    CocxaceLog(@"Lumina", @"info", @"launch", @"process=%@", [[NSProcessInfo processInfo] processName]);
    @autoreleasepool {
        NSLog(@"[CocxaceTweak] Lumina 1.2.6 loaded");

        [LuminaPrefs registerDefaults];

        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        NULL,
                                        LuminaDarwinCallback,
                                        CFSTR("com.cocxace.lumina/reload"),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);

        // AOD follows the real screen state:
        //  - hasBlankedScreen   -> screen turned off (power button / auto-lock)
        //  - hasUnblankedScreen -> screen turned back on
        //  - unlockcomplete     -> device unlocked
        NSArray *screenNotifications = @[@"com.apple.springboard.hasBlankedScreen",
                                         @"com.apple.springboard.hasUnblankedScreen",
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
    }
}

// Destructor: clean up AOD window on respring
__attribute__((destructor)) static void cleanupLumina(void) {
    @autoreleasepool {
        NSLog(@"[CocxaceTweak] Lumina destructor — cleaning up AOD window");
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                LuminaDestroy();
            } @catch (NSException *e) {}
        });
    }
}
