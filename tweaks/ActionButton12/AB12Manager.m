#import "AB12Manager.h"
#import "AB12Prefs.h"
#import <os/log.h>
#import <objc/message.h>
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import "AB12HUDView.h"
#import <notify.h>
#import "CocxaceLog.h"

@interface SBUIController : NSObject
+ (instancetype)sharedInstance;
- (void)launchApplicationWithIdentifier:(NSString *)bundleID suspended:(BOOL)suspended;
- (void)launchApplicationWithIdentifier:(NSString *)bundleID;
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

static void AB12TakeNativeScreenshot(void) {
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
            CocxaceLog(@"ActionButton12", @"error", @"screenshot", @"%@", e);
        }
    });
}

static void PreferencesChangedCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[AB12Manager sharedManager] loadPreferences];
    });
}

@implementation AB12Manager {
    BOOL _windowConfigured;
}

+ (instancetype)sharedManager {
    static AB12Manager *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[AB12Manager alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [AB12Prefs sharedPrefs];
        [self loadPreferences];

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge const void *)(self),
            PreferencesChangedCallback,
            CFSTR("com.cocxace.actionbutton12/reload"),
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );
    }
    return self;
}

- (void)ensureWindowSetup {
    if (_windowConfigured) return;
    @try {
        AB12HUDWindow *window = [AB12HUDWindow sharedWindow];
        AB12ViewController *vc = (AB12ViewController *)window.rootViewController;
        __weak typeof(self) weakSelf = self;
        vc.actionBlock = ^(AB12Action action) {
            [weakSelf handleActionSelection:action];
        };
        vc.dismissBlock = ^{
            [weakSelf hideHUD];
        };
        _windowConfigured = YES;
    } @catch (NSException *e) {
        CocxaceLog(@"ActionButton12", @"error", @"nslog", @"[ActionButton12] Error setting up HUD window: %@", e);
    }
}

- (void)loadPreferences {
    CFPreferencesAppSynchronize(CFSTR("com.cocxace.actionbutton12"));

    // Reset switch handling
    if ([AB12Prefs boolForKey:@"resetDefaults" defaultValue:NO]) {
        NSDictionary *defs = @{
            @"enabled": @YES, @"showSliders": @YES, @"trigger": @(0),
            @"action1": @(0), @"action2": @(1), @"action3": @(2), @"action4": @(3),
            @"disableTorch": @NO, @"disableCamera": @NO, @"disableVoiceMemos": @NO,
            @"disableScreenshot": @NO, @"disableWiFi": @NO, @"disableBluetooth": @NO,
            @"haptics": @YES, @"preset": @(-1), @"resetDefaults": @NO,
            @"actionbutton12Debug": @NO, @"safetyDisabled": @NO
        };
        for (NSString *k in defs) {
            CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)defs[k], CFSTR("com.cocxace.actionbutton12"));
        }
        CFPreferencesAppSynchronize(CFSTR("com.cocxace.actionbutton12"));
    }

    // Preset expansion
    NSInteger preset = [AB12Prefs integerForKey:@"preset" defaultValue:-1];
    if (preset == 0) {
        NSDictionary *m = @{@"disableTorch":@NO,@"disableCamera":@NO,@"disableVoiceMemos":@NO,@"disableScreenshot":@NO,@"disableWiFi":@NO,@"disableBluetooth":@NO,@"showSliders":@YES,@"action1":@(0),@"action2":@(1),@"action3":@(2),@"action4":@(3)};
        for (NSString *k in m) CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)m[k], CFSTR("com.cocxace.actionbutton12"));
        CFPreferencesAppSynchronize(CFSTR("com.cocxace.actionbutton12"));
    } else if (preset == 1) {
        NSDictionary *m = @{@"disableTorch":@NO,@"disableCamera":@NO,@"disableVoiceMemos":@YES,@"disableScreenshot":@YES,@"disableWiFi":@YES,@"disableBluetooth":@YES,@"showSliders":@NO,@"action1":@(0),@"action2":@(1),@"action3":@(0),@"action4":@(1)};
        for (NSString *k in m) CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)m[k], CFSTR("com.cocxace.actionbutton12"));
        CFPreferencesAppSynchronize(CFSTR("com.cocxace.actionbutton12"));
    }

    self.enabled = ![AB12Prefs boolForKey:@"safetyDisabled" defaultValue:NO] &&
                    [AB12Prefs boolForKey:@"enabled" defaultValue:YES];
    self.trigger = (AB12Trigger)[AB12Prefs integerForKey:@"trigger" defaultValue:AB12TriggerPower];
    self.showSliders = [AB12Prefs boolForKey:@"showSliders" defaultValue:YES];
    self.haptics = [AB12Prefs boolForKey:@"haptics" defaultValue:YES];
    self.action1 = (AB12Action)[AB12Prefs integerForKey:@"action1" defaultValue:AB12ActionFlashlight];
    self.action2 = (AB12Action)[AB12Prefs integerForKey:@"action2" defaultValue:AB12ActionCamera];
    self.action3 = (AB12Action)[AB12Prefs integerForKey:@"action3" defaultValue:AB12ActionVoiceMemos];
    self.action4 = (AB12Action)[AB12Prefs integerForKey:@"action4" defaultValue:AB12ActionScreenshot];

    if (!self.enabled && [self isHUDVisible]) {
        [self hideHUD];
    }
}

- (BOOL)isActionDisabled:(AB12Action)action {
    switch (action) {
        case AB12ActionFlashlight: return [AB12Prefs boolForKey:@"disableTorch" defaultValue:NO];
        case AB12ActionCamera:     return [AB12Prefs boolForKey:@"disableCamera" defaultValue:NO];
        case AB12ActionVoiceMemos: return [AB12Prefs boolForKey:@"disableVoiceMemos" defaultValue:NO];
        case AB12ActionScreenshot: return [AB12Prefs boolForKey:@"disableScreenshot" defaultValue:NO];
        case AB12ActionWiFi:       return [AB12Prefs boolForKey:@"disableWiFi" defaultValue:NO];
        case AB12ActionBluetooth:  return [AB12Prefs boolForKey:@"disableBluetooth" defaultValue:NO];
        default: return NO;
    }
}

- (NSArray<NSNumber *> *)currentActions {
    return @[ @(self.action1), @(self.action2), @(self.action3), @(self.action4) ];
}

- (BOOL)isHUDVisible {
    if (!_windowConfigured) return NO;
    return [AB12HUDWindow sharedWindow].isShowing;
}

- (void)buzz {
    if (self.haptics) {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
    }
}

- (void)toggleHUD {
    if (!self.enabled) return;

    static NSTimeInterval lastToggleTime = 0;
    NSTimeInterval now = CACurrentMediaTime();
    if (now - lastToggleTime < 0.45) return;
    lastToggleTime = now;

    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            [self loadPreferences];
            if (!self.enabled) return;
            [self ensureWindowSetup];
            AB12HUDWindow *window = [AB12HUDWindow sharedWindow];
            if (window.isShowing) {
                [self hideHUD];
            } else {
                [self showHUD];
            }
        } @catch (NSException *e) {
            CocxaceLog(@"ActionButton12", @"error", @"nslog", @"[ActionButton12] Error in toggleHUD: %@", e);
        }
    });
}

- (void)destroy {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (_windowConfigured) {
                [[AB12HUDWindow sharedWindow] hideWithCompletion:nil];
            }
        } @catch (NSException *e) {
            CocxaceLog(@"ActionButton12", @"error", @"nslog", @"[ActionButton12] destroy error: %@", e);
        }
    });
}

- (void)showHUD {
    if (!self.enabled) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            [self ensureWindowSetup];
            [self buzz];
            [[AB12HUDWindow sharedWindow] showWithActions:[self currentActions] showSliders:self.showSliders];
        } @catch (NSException *e) {
            CocxaceLog(@"ActionButton12", @"error", @"nslog", @"[ActionButton12] Error in showHUD: %@", e);
        }
    });
}

- (void)hideHUD {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (_windowConfigured) {
                [[AB12HUDWindow sharedWindow] hideWithCompletion:nil];
            }
        } @catch (NSException *e) {
            CocxaceLog(@"ActionButton12", @"error", @"nslog", @"[ActionButton12] Error in hideHUD: %@", e);
        }
    });
}

- (void)handleActionSelection:(AB12Action)action {
    [self buzz];
    __weak typeof(self) weakSelf = self;
    [[AB12HUDWindow sharedWindow] hideWithCompletion:^{
        [weakSelf executeAction:action];
    }];
}

- (void)executeAction:(AB12Action)action {
    if ([self isActionDisabled:action]) return;
    switch (action) {
        case AB12ActionFlashlight: [self toggleFlashlight]; break;
        case AB12ActionCamera:     [self launchAppWithBundleID:@"com.apple.camera"]; break;
        case AB12ActionVoiceMemos: [self launchAppWithBundleID:@"com.apple.VoiceMemos"]; break;
        case AB12ActionScreenshot: AB12TakeNativeScreenshot(); break;
        case AB12ActionWiFi:       [self toggleWiFi]; break;
        case AB12ActionBluetooth:  [self toggleBluetooth]; break;
    }
}

- (void)toggleFlashlight {
    Class captureClass = NSClassFromString(@"AVCaptureDevice");
    if (!captureClass) return;
    AVCaptureDevice *device = [captureClass defaultDeviceWithMediaType:AVMediaTypeVideo];
    if ([device hasTorch] && [device isTorchAvailable]) {
        NSError *error = nil;
        if ([device lockForConfiguration:&error]) {
            if (device.torchMode == AVCaptureTorchModeOn) {
                [device setTorchMode:AVCaptureTorchModeOff];
            } else {
                [device setTorchMode:AVCaptureTorchModeOn];
            }
            [device unlockForConfiguration];
        }
    }
}

- (void)launchAppWithBundleID:(NSString *)bundleID {
    Class uiControllerClass = NSClassFromString(@"SBUIController");
    if (uiControllerClass) {
        id uiController = [uiControllerClass sharedInstance];
        if ([uiController respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)]) {
            [uiController launchApplicationWithIdentifier:bundleID suspended:NO];
            return;
        } else if ([uiController respondsToSelector:@selector(launchApplicationWithIdentifier:)]) {
            [uiController launchApplicationWithIdentifier:bundleID];
            return;
        }
    }
    Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
    if (workspaceClass) {
        id workspace = [workspaceClass defaultWorkspace];
        if ([workspace respondsToSelector:@selector(openApplicationWithBundleID:)]) {
            [workspace openApplicationWithBundleID:bundleID];
        }
    }
}

- (void)toggleWiFi {
    Class wifiClass = NSClassFromString(@"SBWiFiManager");
    if (wifiClass) {
        id wifiMgr = [wifiClass sharedInstance];
        if ([wifiMgr respondsToSelector:@selector(wiFiEnabled)] &&
            [wifiMgr respondsToSelector:@selector(setWiFiEnabled:)]) {
            BOOL current = [wifiMgr wiFiEnabled];
            [wifiMgr setWiFiEnabled:!current];
        }
    }
}

- (void)toggleBluetooth {
    Class btClass = NSClassFromString(@"BluetoothManager");
    if (btClass) {
        id btMgr = [btClass sharedInstance];
        if ([btMgr respondsToSelector:@selector(enabled)] &&
            [btMgr respondsToSelector:@selector(setEnabled:)]) {
            BOOL current = [btMgr enabled];
            [btMgr setEnabled:!current];
        }
    }
}

@end
