// Aura — Action Button HUD for iOS 10.3.3 - 12.5.8 (com.cocxace.aura)
// v1.2.7: real SpringBoard hardware button hooks (SBLockHardwareButtonActions /
// SBLockHardwareButton / SBHomeHardwareButtonActions / SBHomeHardwareButton),
// full 6-action customization, brightness & volume sliders, native screenshot,
// smart ActionButton12 arbitration, non-key overlay window.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>
#import "CocxaceSoftSound.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <os/log.h>

#import "AuraPrefs.h"
#import "AB12Common.h"
#import "CocxaceLog.h"

#pragma mark - Private runtime interfaces

@interface SBUIController : NSObject
+ (instancetype)sharedInstance;
- (void)launchApplicationWithIdentifier:(NSString *)bundleID suspended:(BOOL)suspended;
@end

@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (BOOL)openApplicationWithBundleID:(NSString *)bundleID;
@end

@interface SBWiFiManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)wiFiEnabled;
- (void)setWiFiEnabled:(BOOL)enabled;
@end

@interface BluetoothManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)enabled;
- (void)setEnabled:(BOOL)enabled;
@end

@interface AVSystemController : NSObject
+ (instancetype)sharedAVSystemController;
- (BOOL)getVolume:(float *)volume forCategory:(NSString *)category;
- (BOOL)setVolumeTo:(float)volume forCategory:(NSString *)category;
@end

#pragma mark - Preferences & arbitration

static BOOL AuraEnabled(void) {
    if ([AuraPrefs boolForKey:@"safetyDisabled" defaultValue:NO]) return NO;
    return [AuraPrefs boolForKey:@"enabled" defaultValue:YES];
}

static BOOL AuraHaptics(void) {
    return [AuraPrefs boolForKey:@"haptics" defaultValue:YES];
}

static NSInteger AuraTriggerMode(void) {
    return [AuraPrefs integerForKey:@"trigger" defaultValue:0]; // 0=Power, 1=Home, 2=Both
}

static BOOL AuraShowSliders(void) {
    return [AuraPrefs boolForKey:@"showSliders" defaultValue:YES];
}

static BOOL AuraActionDisabled(AB12Action action) {
    switch (action) {
        case AB12ActionFlashlight: return [AuraPrefs boolForKey:@"disableTorch" defaultValue:NO];
        case AB12ActionCamera:     return [AuraPrefs boolForKey:@"disableCamera" defaultValue:NO];
        case AB12ActionVoiceMemos: return [AuraPrefs boolForKey:@"disableVoiceMemos" defaultValue:NO];
        case AB12ActionScreenshot: return [AuraPrefs boolForKey:@"disableScreenshot" defaultValue:NO];
        default: return NO;
    }
}

// Only yield to ActionButton12 if it is both installed AND actively enabled.
static BOOL AuraShouldYieldToAB12(void) {
    if (![[NSFileManager defaultManager] fileExistsAtPath:@"/Library/MobileSubstrate/DynamicLibraries/ActionButton12.dylib"]) {
        return NO;
    }
    CFTypeRef safe = CFPreferencesCopyAppValue(CFSTR("safetyDisabled"), CFSTR("com.cocxace.actionbutton12"));
    BOOL abSafeOff = NO;
    if (safe) {
        if (CFGetTypeID(safe) == CFBooleanGetTypeID()) abSafeOff = CFBooleanGetValue((CFBooleanRef)safe);
        else if (CFGetTypeID(safe) == CFNumberGetTypeID()) { NSInteger n=0; CFNumberGetValue((CFNumberRef)safe, kCFNumberNSIntegerType, &n); abSafeOff=(n!=0); }
        CFRelease(safe);
    }
    if (abSafeOff) return NO;

    CFTypeRef en = CFPreferencesCopyAppValue(CFSTR("enabled"), CFSTR("com.cocxace.actionbutton12"));
    BOOL abEn = YES;
    if (en) {
        if (CFGetTypeID(en) == CFBooleanGetTypeID()) abEn = CFBooleanGetValue((CFBooleanRef)en);
        else if (CFGetTypeID(en) == CFNumberGetTypeID()) { NSInteger n=0; CFNumberGetValue((CFNumberRef)en, kCFNumberNSIntegerType, &n); abEn=(n!=0); }
        CFRelease(en);
    }
    return abEn;
}

static void AuraTapBuzz(void) {
    if (AuraHaptics()) CocxacePlaySoftAuraTap();
}

static BOOL AuraShouldSuppressHUD(void) {
    @try {
        Class lsmCls = NSClassFromString(@"SBLockScreenManager");
        if (lsmCls && [lsmCls respondsToSelector:@selector(sharedInstance)]) {
            id lsm = ((id (*)(id, SEL))objc_msgSend)(lsmCls, @selector(sharedInstance));
            if (lsm && [lsm respondsToSelector:@selector(isUILocked)] &&
                ((BOOL (*)(id, SEL))objc_msgSend)(lsm, @selector(isUILocked))) return YES;
            if (lsm && [lsm respondsToSelector:@selector(isPasscodeLockVisible)] &&
                ((BOOL (*)(id, SEL))objc_msgSend)(lsm, @selector(isPasscodeLockVisible))) return YES;
        }
    } @catch (NSException *e) {}
    return NO;
}

#pragma mark - Actions

static void AuraTorchToggle(void) {
    @try {
        AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
        if (!device || !device.hasTorch || !device.torchAvailable) return;
        NSError *error = nil;
        if ([device lockForConfiguration:&error]) {
            device.torchMode = (device.torchMode == AVCaptureTorchModeOn)
                                   ? AVCaptureTorchModeOff
                                   : AVCaptureTorchModeOn;
            [device unlockForConfiguration];
        }
    } @catch (NSException *e) {
        CocxaceLog(@"Aura", @"error", @"torch", @"%@", e);
    }
}

static void AuraScreenshot(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.22 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try {
            UIApplication *app = [UIApplication sharedApplication];
            id mgr = nil;
            @try { mgr = [app valueForKey:@"screenshotManager"]; } @catch (NSException *ignored) {}
            if (mgr && [mgr respondsToSelector:NSSelectorFromString(@"saveScreenshots")]) {
                ((void (*)(id, SEL))objc_msgSend)(mgr, NSSelectorFromString(@"saveScreenshots"));
                return;
            }
            id combo = nil;
            @try { combo = [app valueForKey:@"combinationHardwareButton"]; } @catch (NSException *ignored) {}
            id actions = nil;
            @try { actions = [combo valueForKey:@"buttonActions"]; } @catch (NSException *ignored) {}
            if (actions && [actions respondsToSelector:NSSelectorFromString(@"performTakeScreenshotAction")]) {
                ((void (*)(id, SEL))objc_msgSend)(actions, NSSelectorFromString(@"performTakeScreenshotAction"));
                return;
            }
            Class shotter = NSClassFromString(@"SBScreenShotter");
            if (shotter && [shotter respondsToSelector:@selector(sharedInstance)]) {
                id s = [shotter performSelector:@selector(sharedInstance)];
                SEL saveSel = NSSelectorFromString(@"saveScreenshot:");
                if (s && [s respondsToSelector:saveSel]) {
                    ((void (*)(id, SEL, BOOL))objc_msgSend)(s, saveSel, YES);
                    return;
                }
            }
        } @catch (NSException *e) {
            CocxaceLog(@"Aura", @"error", @"screenshot", @"%@", e);
        }
    });
}

static void AuraLaunchApp(NSString *bundleID) {
    @try {
        Class cls = NSClassFromString(@"SBUIController");
        if (cls) {
            id ui = [cls performSelector:@selector(sharedInstance)];
            if (ui && [ui respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)]) {
                [ui launchApplicationWithIdentifier:bundleID suspended:NO];
                return;
            }
        }
        Class ws = NSClassFromString(@"LSApplicationWorkspace");
        if (ws && [ws respondsToSelector:@selector(defaultWorkspace)]) {
            id w = [ws performSelector:@selector(defaultWorkspace)];
            if (w && [w respondsToSelector:@selector(openApplicationWithBundleID:)]) {
                [w openApplicationWithBundleID:bundleID];
            }
        }
    } @catch (NSException *e) {
        CocxaceLog(@"Aura", @"error", @"launch", @"%@", e);
    }
}

static void AuraToggleWiFi(void) {
    @try {
        Class c = NSClassFromString(@"SBWiFiManager");
        if (c && [c respondsToSelector:@selector(sharedInstance)]) {
            id m = [c performSelector:@selector(sharedInstance)];
            if (m && [m respondsToSelector:@selector(wiFiEnabled)] && [m respondsToSelector:@selector(setWiFiEnabled:)]) {
                [m setWiFiEnabled:![m wiFiEnabled]];
            }
        }
    } @catch (NSException *e) {}
}

static void AuraToggleBluetooth(void) {
    @try {
        Class c = NSClassFromString(@"BluetoothManager");
        if (c && [c respondsToSelector:@selector(sharedInstance)]) {
            id m = [c performSelector:@selector(sharedInstance)];
            if (m && [m respondsToSelector:@selector(enabled)] && [m respondsToSelector:@selector(setEnabled:)]) {
                [m setEnabled:![m enabled]];
            }
        }
    } @catch (NSException *e) {}
}

static NSString *AuraGlyphForAction(AB12Action act) {
    switch (act) {
        case AB12ActionFlashlight: return @"\U0001F526";
        case AB12ActionCamera:     return @"\U0001F4F7";
        case AB12ActionVoiceMemos: return @"\U0001F399";
        case AB12ActionScreenshot: return @"\U0001F4F8";
        case AB12ActionWiFi:       return @"Wi-Fi";
        case AB12ActionBluetooth:  return @"BT";
        default: return @"•";
    }
}

#pragma mark - Non-key Window & Panel VC

@interface AuraWindow : UIWindow
@end

@implementation AuraWindow
- (BOOL)_canAffectStatusBarAppearance { return NO; }
@end

@interface AuraVC : UIViewController
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) NSMutableArray<UIButton *> *buttons;
@property (nonatomic, strong) UIView *slidersBox;
@property (nonatomic, strong) UISlider *brightnessSlider;
@property (nonatomic, strong) UISlider *volumeSlider;
- (void)refreshLayoutFromPrefs;
- (void)dismissPanel;
@end

@implementation AuraVC

- (BOOL)shouldAutorotate { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.22];
    self.buttons = [NSMutableArray arrayWithCapacity:4];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(backgroundTapped:)];
    [self.view addGestureRecognizer:tap];

    self.panel = [[UIView alloc] initWithFrame:CGRectZero];
    self.panel.layer.cornerRadius = 22.0;
    self.panel.clipsToBounds = YES;
    self.panel.layer.borderWidth = 1.0;
    self.panel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.20].CGColor;
    [self.view addSubview:self.panel];

    UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleDark];
    self.blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
    self.blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.panel addSubview:self.blurView];

    for (int i = 0; i < 4; i++) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.layer.cornerRadius = 16.0;
        btn.clipsToBounds = YES;
        btn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
        [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [btn addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.panel addSubview:btn];
        [self.buttons addObject:btn];
    }

    self.slidersBox = [[UIView alloc] initWithFrame:CGRectZero];
    [self.panel addSubview:self.slidersBox];

    self.brightnessSlider = [[UISlider alloc] initWithFrame:CGRectZero];
    self.brightnessSlider.minimumValue = 0.0;
    self.brightnessSlider.maximumValue = 1.0;
    self.brightnessSlider.minimumTrackTintColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.0 alpha:1.0];
    [self.brightnessSlider addTarget:self action:@selector(brightnessChanged:) forControlEvents:UIControlEventValueChanged];
    [self.slidersBox addSubview:self.brightnessSlider];

    self.volumeSlider = [[UISlider alloc] initWithFrame:CGRectZero];
    self.volumeSlider.minimumValue = 0.0;
    self.volumeSlider.maximumValue = 1.0;
    self.volumeSlider.minimumTrackTintColor = [UIColor colorWithRed:0.15 green:0.65 blue:1.0 alpha:1.0];
    [self.volumeSlider addTarget:self action:@selector(volumeChanged:) forControlEvents:UIControlEventValueChanged];
    [self.slidersBox addSubview:self.volumeSlider];

    [self refreshLayoutFromPrefs];
}

- (void)refreshLayoutFromPrefs {
    CGFloat W = [UIScreen mainScreen].bounds.size.width;
    CGFloat H = [UIScreen mainScreen].bounds.size.height;
    BOOL showSliders = AuraShowSliders();
    CGFloat panelW = MIN(W - 60.0, 212.0);
    CGFloat panelH = showSliders ? 290.0 : 212.0;

    self.panel.frame = CGRectMake((W - panelW) / 2.0, (H - panelH) / 2.0, panelW, panelH);
    self.blurView.frame = self.panel.bounds;

    NSArray<NSNumber *> *actions = @[
        @([AuraPrefs integerForKey:@"action1" defaultValue:AB12ActionFlashlight]),
        @([AuraPrefs integerForKey:@"action2" defaultValue:AB12ActionCamera]),
        @([AuraPrefs integerForKey:@"action3" defaultValue:AB12ActionVoiceMemos]),
        @([AuraPrefs integerForKey:@"action4" defaultValue:AB12ActionScreenshot])
    ];

    CGFloat pad = 18.0;
    CGFloat gap = 12.0;
    CGFloat cell = (panelW - pad * 2.0 - gap) / 2.0;
    for (int i = 0; i < 4; i++) {
        int r = i / 2, c = i % 2;
        UIButton *btn = self.buttons[(NSUInteger)i];
        AB12Action act = (AB12Action)[actions[(NSUInteger)i] integerValue];
        btn.frame = CGRectMake(pad + c * (cell + gap), pad + r * (cell + gap), cell, cell);
        btn.tag = (NSInteger)act;
        NSString *g = AuraGlyphForAction(act);
        btn.titleLabel.font = (g.length <= 2) ? [UIFont systemFontOfSize:26.0] : [UIFont boldSystemFontOfSize:15.0];
        [btn setTitle:g forState:UIControlStateNormal];
        BOOL disabled = AuraActionDisabled(act);
        btn.alpha = disabled ? 0.35 : 1.0;
    }

    self.slidersBox.hidden = !showSliders;
    if (showSliders) {
        CGFloat sy = pad + cell * 2.0 + gap + 12.0;
        self.slidersBox.frame = CGRectMake(pad, sy, panelW - pad * 2.0, 74.0);
        self.brightnessSlider.frame = CGRectMake(0.0, 0.0, self.slidersBox.bounds.size.width, 30.0);
        self.volumeSlider.frame = CGRectMake(0.0, 38.0, self.slidersBox.bounds.size.width, 30.0);
        self.brightnessSlider.value = [UIScreen mainScreen].brightness;
        float vol = 0.5f;
        Class avClass = NSClassFromString(@"AVSystemController");
        if (avClass && [avClass respondsToSelector:@selector(sharedAVSystemController)]) {
            [[avClass sharedAVSystemController] getVolume:&vol forCategory:@"Audio/Video"];
        }
        self.volumeSlider.value = vol;
    }
}

- (void)brightnessChanged:(UISlider *)s {
    [UIScreen mainScreen].brightness = s.value;
}

- (void)volumeChanged:(UISlider *)s {
    Class avClass = NSClassFromString(@"AVSystemController");
    if (avClass && [avClass respondsToSelector:@selector(sharedAVSystemController)]) {
        [[avClass sharedAVSystemController] setVolumeTo:s.value forCategory:@"Audio/Video"];
    }
}

- (void)backgroundTapped:(UITapGestureRecognizer *)g {
    CGPoint pt = [g locationInView:self.view];
    if (!CGRectContainsPoint(self.panel.frame, pt)) {
        [self dismissPanel];
    }
}

- (void)dismissPanel {
    [UIView animateWithDuration:0.18 animations:^{
        self.panel.transform = CGAffineTransformMakeScale(0.82, 0.82);
        self.view.alpha = 0.0;
    } completion:^(BOOL finished) {
        self.view.window.hidden = YES;
        self.panel.transform = CGAffineTransformIdentity;
    }];
}

- (void)actionTapped:(UIButton *)btn {
    AuraTapBuzz();
    AB12Action act = (AB12Action)btn.tag;
    [self dismissPanel];
    if (AuraActionDisabled(act)) return;
    @try {
        switch (act) {
            case AB12ActionFlashlight: AuraTorchToggle(); break;
            case AB12ActionCamera:     AuraLaunchApp(@"com.apple.camera"); break;
            case AB12ActionVoiceMemos: AuraLaunchApp(@"com.apple.VoiceMemos"); break;
            case AB12ActionScreenshot: AuraScreenshot(); break;
            case AB12ActionWiFi:       AuraToggleWiFi(); break;
            case AB12ActionBluetooth:  AuraToggleBluetooth(); break;
            default: break;
        }
    } @catch (NSException *e) {
        CocxaceLog(@"Aura", @"error", @"action", @"%@", e);
    }
}

@end

#pragma mark - Manager

@interface AuraManager : NSObject
+ (instancetype)shared;
- (BOOL)isVisible;
- (void)toggleHUD;
- (void)hideHUD;
- (void)destroy;
@property (nonatomic, strong) AuraWindow *window;
@end

@implementation AuraManager

+ (instancetype)shared {
    static AuraManager *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[AuraManager alloc] init]; });
    return s;
}

- (BOOL)isVisible {
    return (self.window != nil && !self.window.hidden);
}

- (void)hideHUD {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.window && !self.window.hidden) {
            [((AuraVC *)self.window.rootViewController) dismissPanel];
        }
    });
}

- (void)toggleHUD {
    static NSTimeInterval lastToggle = 0;
    NSTimeInterval now = CACurrentMediaTime();
    if (now - lastToggle < 0.45) return;
    lastToggle = now;

    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (!self.window) {
                self.window = [[AuraWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
                self.window.screen = [UIScreen mainScreen];
                self.window.windowLevel = UIWindowLevelAlert + 50.0;
                self.window.backgroundColor = [UIColor clearColor];
                self.window.rootViewController = [[AuraVC alloc] init];
            }
            AuraVC *vc = (AuraVC *)self.window.rootViewController;
            if (!self.window.hidden) {
                [vc dismissPanel];
            } else {
                AuraTapBuzz();
                self.window.frame = [UIScreen mainScreen].bounds;
                [vc refreshLayoutFromPrefs];
                vc.panel.transform = CGAffineTransformMakeScale(0.75, 0.75);
                vc.view.alpha = 0.0;
                self.window.hidden = NO;
                [UIView animateWithDuration:0.32
                                      delay:0.0
                     usingSpringWithDamping:0.75
                      initialSpringVelocity:0.6
                                    options:UIViewAnimationOptionCurveEaseInOut
                                 animations:^{
                    vc.panel.transform = CGAffineTransformIdentity;
                    vc.view.alpha = 1.0;
                } completion:nil];
            }
        } @catch (NSException *e) {
            CocxaceLog(@"Aura", @"error", @"exception", @"%@", e);
        }
    });
}

- (void)destroy {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (self.window) {
                self.window.hidden = YES;
                self.window.rootViewController = nil;
                self.window = nil;
            }
        } @catch (NSException *e) {}
    });
}

@end

#pragma mark - Darwin Reload

static void AuraDarwinCallback(CFNotificationCenterRef center, void *observer,
                               CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            CFPreferencesAppSynchronize(CFSTR("com.cocxace.aura"));
            if ([AuraPrefs boolForKey:@"resetDefaults" defaultValue:NO]) {
                NSDictionary *defs = @{
                    @"enabled":@YES,@"showSliders":@YES,@"trigger":@(0),
                    @"action1":@(0),@"action2":@(1),@"action3":@(2),@"action4":@(3),
                    @"disableTorch":@NO,@"disableCamera":@NO,@"disableVoiceMemos":@NO,@"disableScreenshot":@NO,
                    @"haptics":@YES,@"preset":@(-1),@"resetDefaults":@NO,@"auraDebug":@NO,@"safetyDisabled":@NO
                };
                for (NSString *k in defs) CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)defs[k], CFSTR("com.cocxace.aura"));
                CFPreferencesAppSynchronize(CFSTR("com.cocxace.aura"));
            }
            NSInteger preset = [AuraPrefs integerForKey:@"preset" defaultValue:-1];
            if (preset == 0) {
                NSDictionary *m = @{@"disableTorch":@NO,@"disableCamera":@NO,@"disableVoiceMemos":@NO,@"disableScreenshot":@NO,@"showSliders":@YES,@"action1":@(0),@"action2":@(1),@"action3":@(2),@"action4":@(3)};
                for (NSString *k in m) CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)m[k], CFSTR("com.cocxace.aura"));
                CFPreferencesAppSynchronize(CFSTR("com.cocxace.aura"));
            } else if (preset == 1) {
                NSDictionary *m = @{@"disableTorch":@NO,@"disableCamera":@NO,@"disableVoiceMemos":@YES,@"disableScreenshot":@YES,@"showSliders":@NO,@"action1":@(0),@"action2":@(1),@"action3":@(0),@"action4":@(1)};
                for (NSString *k in m) CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)m[k], CFSTR("com.cocxace.aura"));
                CFPreferencesAppSynchronize(CFSTR("com.cocxace.aura"));
            }
            if (!AuraEnabled() && [[AuraManager shared] isVisible]) {
                [[AuraManager shared] hideHUD];
            }
        } @catch (NSException *e) {}
    });
}

#pragma mark - Real iOS 10-12 Hardware Button Hooks

static void (*orig_lockLongPressActions)(id, SEL);
static void (*orig_lockLongPressGesture)(id, SEL, id);
static void (*orig_homeDoublePressDown)(id, SEL);
static void (*orig_homeDoublePressUp)(id, SEL, id);

static BOOL AuraCanTriggerPower(void) {
    if (!AuraEnabled() || AuraShouldYieldToAB12() || AuraShouldSuppressHUD()) return NO;
    NSInteger trig = AuraTriggerMode();
    return (trig == 0 || trig == 2);
}

static BOOL AuraCanTriggerHome(void) {
    if (!AuraEnabled() || AuraShouldYieldToAB12() || AuraShouldSuppressHUD()) return NO;
    NSInteger trig = AuraTriggerMode();
    return (trig == 1 || trig == 2);
}

static void hook_lockLongPressActions(id self, SEL _cmd) {
    if (AuraCanTriggerPower()) {
        if ([[AuraManager shared] isVisible]) {
            [[AuraManager shared] hideHUD];
            if (orig_lockLongPressActions) orig_lockLongPressActions(self, _cmd);
            return;
        }
        [[AuraManager shared] toggleHUD];
        return;
    }
    if (orig_lockLongPressActions) orig_lockLongPressActions(self, _cmd);
}

static void hook_lockLongPressGesture(id self, SEL _cmd, id recognizer) {
    if (AuraCanTriggerPower()) {
        BOOL began = YES;
        if ([recognizer isKindOfClass:[UIGestureRecognizer class]]) {
            began = ([(UIGestureRecognizer *)recognizer state] == UIGestureRecognizerStateBegan);
        }
        if (began) {
            if ([[AuraManager shared] isVisible]) {
                [[AuraManager shared] hideHUD];
                if (orig_lockLongPressGesture) orig_lockLongPressGesture(self, _cmd, recognizer);
                return;
            }
            [[AuraManager shared] toggleHUD];
            return;
        }
        return;
    }
    if (orig_lockLongPressGesture) orig_lockLongPressGesture(self, _cmd, recognizer);
}

static void hook_homeDoublePressDown(id self, SEL _cmd) {
    if (AuraCanTriggerHome()) {
        [[AuraManager shared] toggleHUD];
        return;
    }
    if (orig_homeDoublePressDown) orig_homeDoublePressDown(self, _cmd);
}

static void hook_homeDoublePressUp(id self, SEL _cmd, id recognizer) {
    if (AuraCanTriggerHome()) {
        BOOL ended = YES;
        if ([recognizer isKindOfClass:[UIGestureRecognizer class]]) {
            ended = ([(UIGestureRecognizer *)recognizer state] == UIGestureRecognizerStateEnded);
        }
        if (ended) {
            [[AuraManager shared] toggleHUD];
            return;
        }
        return;
    }
    if (orig_homeDoublePressUp) orig_homeDoublePressUp(self, _cmd, recognizer);
}

__attribute__((constructor)) static void initAura() {
    CocxaceLog(@"Aura", @"info", @"launch", @"process=%@", [[NSProcessInfo processInfo] processName]);
    @autoreleasepool {
        [AuraPrefs sharedPrefs];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        NULL,
                                        AuraDarwinCallback,
                                        CFSTR("com.cocxace.aura/reload"),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);

        Class lockActs = objc_getClass("SBLockHardwareButtonActions");
        if (lockActs) {
            Method m = class_getInstanceMethod(lockActs, sel_registerName("performLongPressActions"));
            if (m) orig_lockLongPressActions = (void (*)(id, SEL))method_setImplementation(m, (IMP)hook_lockLongPressActions);
        }
        Class lockBtn = objc_getClass("SBLockHardwareButton");
        if (lockBtn) {
            Method m = class_getInstanceMethod(lockBtn, sel_registerName("longPress:"));
            if (m) orig_lockLongPressGesture = (void (*)(id, SEL, id))method_setImplementation(m, (IMP)hook_lockLongPressGesture);
        }
        Class homeActs = objc_getClass("SBHomeHardwareButtonActions");
        if (homeActs) {
            Method m = class_getInstanceMethod(homeActs, sel_registerName("performDoublePressDownActions"));
            if (m) orig_homeDoublePressDown = (void (*)(id, SEL))method_setImplementation(m, (IMP)hook_homeDoublePressDown);
        }
        Class homeBtn = objc_getClass("SBHomeHardwareButton");
        if (homeBtn) {
            Method m = class_getInstanceMethod(homeBtn, sel_registerName("doublePressUp:"));
            if (m) orig_homeDoublePressUp = (void (*)(id, SEL, id))method_setImplementation(m, (IMP)hook_homeDoublePressUp);
        }
    }
}

__attribute__((destructor)) static void cleanupAura(void) {
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try { [[AuraManager shared] destroy]; } @catch (NSException *e) {}
        });
    }
}
