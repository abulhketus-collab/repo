#import "GlintTorchObserver.h"
#import "GlintStateManager.h"
#import "GlintPrefs.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <os/log.h>
#import "CocxaceLog.h"

static BOOL gTorchInstalled = NO;
static IMP gOrigSetTorchMode = NULL;
static IMP gOrigSetTorchLevel = NULL;
static IMP gOrigSBFlashlightSetLevel = NULL;

static void GlintNotifyTorchChanged(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            [[GlintStateManager sharedManager] updateTorchState];
        } @catch (NSException *e) {
        }
    });
}

static void hook_setTorchMode(id self, SEL _cmd, AVCaptureTorchMode mode) {
    if (gOrigSetTorchMode) {
        ((void (*)(id, SEL, AVCaptureTorchMode))gOrigSetTorchMode)(self, _cmd, mode);
    }
    GlintNotifyTorchChanged();
}

static BOOL hook_setTorchLevel(id self, SEL _cmd, float level, NSError **outError) {
    BOOL ok = NO;
    if (gOrigSetTorchLevel) {
        ok = ((BOOL (*)(id, SEL, float, NSError **))gOrigSetTorchLevel)(self, _cmd, level, outError);
    }
    GlintNotifyTorchChanged();
    return ok;
}

static BOOL hook_sbFlashlightSetLevel(id self, SEL _cmd, NSUInteger level, id reason) {
    BOOL ok = NO;
    if (gOrigSBFlashlightSetLevel) {
        ok = ((BOOL (*)(id, SEL, NSUInteger, id))gOrigSBFlashlightSetLevel)(self, _cmd, level, reason);
    }
    GlintNotifyTorchChanged();
    return ok;
}

@interface GlintTorchObserver ()
+ (instancetype)sharedObserver;
- (void)deviceChanged:(NSNotification *)note;
@end

@implementation GlintTorchObserver

+ (instancetype)sharedObserver {
    static GlintTorchObserver *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [[self alloc] init];
    });
    return s;
}

+ (void)install {
    if (gTorchInstalled) return;
    if (![GlintPrefs boolForKey:@"glintShowTorch" defaultValue:YES]) return;
    @try {
        GlintTorchObserver *obs = [self sharedObserver];
        [[NSNotificationCenter defaultCenter] addObserver:obs
                                                 selector:@selector(deviceChanged:)
                                                     name:AVCaptureDeviceWasConnectedNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:obs
                                                 selector:@selector(deviceChanged:)
                                                     name:AVCaptureDeviceWasDisconnectedNotification
                                                   object:nil];

        Class avCls = NSClassFromString(@"AVCaptureDevice");
        if (avCls) {
            Method m1 = class_getInstanceMethod(avCls, @selector(setTorchMode:));
            if (m1 && !gOrigSetTorchMode) {
                gOrigSetTorchMode = method_setImplementation(m1, (IMP)hook_setTorchMode);
            }
            Method m2 = class_getInstanceMethod(avCls, @selector(setTorchModeOnWithLevel:error:));
            if (m2 && !gOrigSetTorchLevel) {
                gOrigSetTorchLevel = method_setImplementation(m2, (IMP)hook_setTorchLevel);
            }
        }
        Class sbFlash = NSClassFromString(@"SBUIFlashlightController");
        if (sbFlash) {
            Method m3 = class_getInstanceMethod(sbFlash, NSSelectorFromString(@"setLevel:withReason:"));
            if (m3 && !gOrigSBFlashlightSetLevel) {
                gOrigSBFlashlightSetLevel = method_setImplementation(m3, (IMP)hook_sbFlashlightSetLevel);
            }
        }
        gTorchInstalled = YES;
        [[GlintStateManager sharedManager] updateTorchState];
    } @catch (NSException *e) {
        CocxaceLog(@"Glint", @"error", @"torch_install", @"%@", e);
    }
}

+ (void)uninstall {
    if (!gTorchInstalled) return;
    [[NSNotificationCenter defaultCenter] removeObserver:[self sharedObserver]];
    Class avCls = NSClassFromString(@"AVCaptureDevice");
    if (avCls) {
        Method m1 = class_getInstanceMethod(avCls, @selector(setTorchMode:));
        if (m1 && gOrigSetTorchMode) { method_setImplementation(m1, gOrigSetTorchMode); gOrigSetTorchMode = NULL; }
        Method m2 = class_getInstanceMethod(avCls, @selector(setTorchModeOnWithLevel:error:));
        if (m2 && gOrigSetTorchLevel) { method_setImplementation(m2, gOrigSetTorchLevel); gOrigSetTorchLevel = NULL; }
    }
    Class sbFlash = NSClassFromString(@"SBUIFlashlightController");
    if (sbFlash) {
        Method m3 = class_getInstanceMethod(sbFlash, NSSelectorFromString(@"setLevel:withReason:"));
        if (m3 && gOrigSBFlashlightSetLevel) { method_setImplementation(m3, gOrigSBFlashlightSetLevel); gOrigSBFlashlightSetLevel = NULL; }
    }
    gTorchInstalled = NO;
}

+ (BOOL)hasTorch {
    AVCaptureDevice *d = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!d) return NO;
    if ([d respondsToSelector:@selector(hasTorch)]) return [d hasTorch];
    if ([d respondsToSelector:@selector(isTorchAvailable)]) return [d isTorchAvailable];
    return NO;
}

+ (BOOL)isTorchOn {
    @try {
        Class sbFlash = NSClassFromString(@"SBUIFlashlightController");
        if (sbFlash && [sbFlash respondsToSelector:@selector(sharedInstance)]) {
            id ctrl = [sbFlash performSelector:@selector(sharedInstance)];
            SEL levelSel = NSSelectorFromString(@"level");
            if (ctrl && [ctrl respondsToSelector:levelSel]) {
                NSUInteger lvl = ((NSUInteger (*)(id, SEL))objc_msgSend)(ctrl, levelSel);
                if (lvl > 0) return YES;
            }
        }
        AVCaptureDevice *d = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
        if (!d) return NO;
        if ([d respondsToSelector:@selector(isTorchActive)] && [d isTorchActive]) return YES;
        return d.torchMode == AVCaptureTorchModeOn;
    } @catch (NSException *e) {
        return NO;
    }
}

+ (void)setTorchOn:(BOOL)on {
    AVCaptureDevice *d = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!d) return;
    NSError *err = nil;
    if ([d lockForConfiguration:&err]) {
        if (on) {
            if ([d isTorchModeSupported:AVCaptureTorchModeOn]) {
                [d setTorchModeOnWithLevel:1.0 error:&err];
            }
        } else {
            [d setTorchMode:AVCaptureTorchModeOff];
        }
        [d unlockForConfiguration];
    }
    if (err) os_log(OS_LOG_DEFAULT, "[GlintTorch] lock error: %@", err);
    [[GlintStateManager sharedManager] updateTorchState];
}

- (void)deviceChanged:(NSNotification *)note {
    GlintNotifyTorchChanged();
}

@end
