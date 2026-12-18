// Volt — battery percent color for iOS 10.3.3 - 12.5.8 (com.cocxace.volt)
// v1.2.7: hooks UIStatusBarBatteryPercentItemView -contentsImage across UIKit
// (tinting _UILegibilityImageSet.image via CoreGraphics kCGBlendModeSourceIn)
// plus iOS 12 _UIStatusBarStringView fallback, with live Darwin & battery refresh.

#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <CoreFoundation/CoreFoundation.h>
#import <os/log.h>

#import "VoltPrefs.h"
#import "CocxaceLog.h"

#define VOLT_APP CFSTR("com.cocxace.volt")

#pragma mark - Preferences

static BOOL VoltLooseBool(CFStringRef key, BOOL fallback) {
    @try {
        CFTypeRef raw = CFPreferencesCopyAppValue(key, VOLT_APP);
        if (!raw) return fallback;
        BOOL result = fallback;
        if (CFGetTypeID(raw) == CFBooleanGetTypeID()) {
            result = CFBooleanGetValue((CFBooleanRef)raw);
        } else if (CFGetTypeID(raw) == CFNumberGetTypeID()) {
            NSInteger v = 0;
            CFNumberGetValue((CFNumberRef)raw, kCFNumberNSIntegerType, &v);
            result = (v != 0);
        } else if (CFGetTypeID(raw) == CFStringGetTypeID()) {
            result = [(__bridge NSString *)raw boolValue];
        }
        CFRelease(raw);
        return result;
    } @catch (NSException *e) {
        return fallback;
    }
}

static BOOL VoltIsActive(void) {
    if (VoltLooseBool(CFSTR("safetyDisabled"), NO)) return NO;
    return VoltLooseBool(CFSTR("enabled"), YES);
}

static float VoltNumber(NSString *key, float fallback) {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, VOLT_APP);
    float result = fallback;
    if (val) {
        if (CFGetTypeID(val) == CFNumberGetTypeID()) {
            CGFloat tmp = fallback;
            CFNumberGetValue((CFNumberRef)val, kCFNumberCGFloatType, &tmp);
            result = (float)tmp;
        } else if (CFGetTypeID(val) == CFStringGetTypeID()) {
            result = [(__bridge NSString *)val floatValue];
        }
        CFRelease(val);
    }
    return result;
}

static NSInteger VoltChoice(NSString *key, NSInteger fallback) {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, VOLT_APP);
    NSInteger result = fallback;
    if (val) {
        if (CFGetTypeID(val) == CFNumberGetTypeID()) {
            CFNumberGetValue((CFNumberRef)val, kCFNumberNSIntegerType, &result);
        } else if (CFGetTypeID(val) == CFStringGetTypeID()) {
            result = [(__bridge NSString *)val integerValue];
        }
        CFRelease(val);
    }
    return result;
}

typedef NS_ENUM(NSUInteger, VoltZone) {
    VoltZoneHigh = 0,
    VoltZoneMid = 1,
    VoltZoneLow = 2,
};

static UIColor *VoltColorForChoice(NSInteger choice) {
    switch (choice) {
        case 1: return [UIColor colorWithRed:1.0 green:0.82 blue:0.1 alpha:1.0];
        case 2: return [UIColor colorWithRed:1.0 green:0.25 blue:0.25 alpha:1.0];
        case 3: return [UIColor colorWithRed:0.16 green:0.72 blue:0.8 alpha:1.0];
        case 4: return [UIColor colorWithRed:1.0 green:0.45 blue:0.1 alpha:1.0];
        case 5: return [UIColor colorWithRed:0.68 green:0.35 blue:0.9 alpha:1.0];
        case 6: return [UIColor colorWithRed:0.2 green:0.55 blue:1.0 alpha:1.0];
        case 7: return [UIColor colorWithRed:1.0 green:0.35 blue:0.7 alpha:1.0];
        case 8: return [UIColor whiteColor];
        case 0: default: return [UIColor colorWithRed:0.2 green:0.85 blue:0.35 alpha:1.0];
    }
}

static UIColor *VoltColorFromHex(NSString *raw, UIColor *fallback) {
    if (![raw isKindOfClass:[NSString class]] || raw.length < 6) return fallback;
    NSString *hex = [raw stringByReplacingOccurrencesOfString:@"#" withString:@""];
    if (hex.length != 6) return fallback;
    unsigned int value = 0;
    NSScanner *scanner = [NSScanner scannerWithString:hex];
    if (![scanner scanHexInt:&value]) return fallback;
    return [UIColor colorWithRed:((value >> 16) & 0xFF) / 255.0
                           green:((value >> 8) & 0xFF) / 255.0
                            blue:(value & 0xFF) / 255.0
                           alpha:1.0];
}

static UIColor *VoltZoneColor(VoltZone zone, UIColor *fallback) {
    NSString *hexKey = (zone == VoltZoneHigh) ? @"highColor" : (zone == VoltZoneMid) ? @"midColor" : @"lowColor";
    NSString *choiceKey = (zone == VoltZoneHigh) ? @"highColorChoice"
                          : (zone == VoltZoneMid) ? @"midColorChoice"
                                                  : @"lowColorChoice";
    CFTypeRef hexValue = CFPreferencesCopyAppValue((__bridge CFStringRef)hexKey, VOLT_APP);
    NSString *hex = nil;
    if (hexValue) {
        if (CFGetTypeID(hexValue) == CFStringGetTypeID()) {
            hex = [(__bridge NSString *)hexValue copy];
        }
        CFRelease(hexValue);
    }
    if (hex && hex.length >= 6) {
        return VoltColorFromHex(hex, fallback);
    }
    NSInteger choice = VoltChoice(choiceKey, (NSInteger)zone);
    return VoltColorForChoice(choice);
}

static float VoltPercent(void) {
    @try {
        UIDevice *device = [UIDevice currentDevice];
        if (!device.isBatteryMonitoringEnabled) [device setBatteryMonitoringEnabled:YES];
        float rawLevel = device.batteryLevel;
        if (rawLevel < 0.0f) return -1.0f;
        return rawLevel * 100.0f;
    } @catch (NSException *e) {
        return -1.0f;
    }
}

static UIColor *VoltCurrentColor(void) {
    float level = VoltPercent();
    if (level < 0.0f) return nil;
    float highAt = VoltNumber(@"highThreshold", 40.0f);
    float lowAt = VoltNumber(@"lowThreshold", 20.0f);
    if (lowAt > highAt) lowAt = highAt;

    if (level > highAt) {
        return VoltZoneColor(VoltZoneHigh, [UIColor colorWithRed:0.2 green:0.85 blue:0.35 alpha:1.0]);
    } else if (level > lowAt) {
        return VoltZoneColor(VoltZoneMid, [UIColor colorWithRed:1.0 green:0.82 blue:0.1 alpha:1.0]);
    } else {
        return VoltZoneColor(VoltZoneLow, [UIColor colorWithRed:1.0 green:0.25 blue:0.25 alpha:1.0]);
    }
}

static UIImage *VoltTintImage(UIImage *src, UIColor *color) {
    if (!src || !color || src.size.width <= 0.0 || src.size.height <= 0.0) return src;
    UIGraphicsBeginImageContextWithOptions(src.size, NO, src.scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) {
        UIGraphicsEndImageContext();
        return src;
    }
    CGRect rect = CGRectMake(0.0, 0.0, src.size.width, src.size.height);
    [src drawInRect:rect];
    CGContextSetBlendMode(ctx, kCGBlendModeSourceIn);
    [color setFill];
    CGContextFillRect(ctx, rect);
    UIImage *tinted = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return tinted ?: src;
}

#pragma mark - Live refresh helpers

static void VoltRefreshStatusBarViewsIn(UIView *view) {
    if (!view) return;
    Class pctCls = objc_getClass("UIStatusBarBatteryPercentItemView");
    if (pctCls && [view isKindOfClass:pctCls]) {
        SEL upd = sel_registerName("updateContentsAndWidth");
        if ([view respondsToSelector:upd]) {
            ((void (*)(id, SEL))objc_msgSend)(view, upd);
        }
        [view setNeedsDisplay];
    }
    for (UIView *sub in view.subviews) {
        VoltRefreshStatusBarViewsIn(sub);
    }
}

static void VoltRefreshStatusBar(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            UIApplication *app = [UIApplication sharedApplication];
            id sbWin = nil;
            @try { sbWin = [app valueForKey:@"statusBarWindow"]; } @catch (NSException *ignored) {}
            if ([sbWin isKindOfClass:[UIView class]]) {
                VoltRefreshStatusBarViewsIn((UIView *)sbWin);
            }
            for (UIWindow *w in app.windows) {
                VoltRefreshStatusBarViewsIn(w);
            }
            Class aggCls = objc_getClass("SBStatusBarStateAggregator");
            if (aggCls && [aggCls respondsToSelector:@selector(sharedInstance)]) {
                id agg = ((id (*)(id, SEL))objc_msgSend)((id)aggCls, @selector(sharedInstance));
                SEL batSel = sel_registerName("_updateAllInternalBatteryItems");
                if (agg && [agg respondsToSelector:batSel]) {
                    ((void (*)(id, SEL))objc_msgSend)(agg, batSel);
                }
            }
        } @catch (NSException *e) {
        }
    });
}

#pragma mark - Darwin reload

static void VoltWriteDict(NSDictionary *defs) {
    for (NSString *k in defs) {
        CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)defs[k], VOLT_APP);
    }
    CFPreferencesAppSynchronize(VOLT_APP);
}

static void VoltApplyPreset(void) {
    @try {
        NSInteger preset = VoltChoice(@"preset", -1);
        if (preset == 0) {
            VoltWriteDict(@{ @"highThreshold": @(40.0), @"lowThreshold": @(20.0),
                             @"highColorChoice": @(0), @"midColorChoice": @(1), @"lowColorChoice": @(2) });
        } else if (preset == 1) {
            VoltWriteDict(@{ @"highThreshold": @(40.0), @"lowThreshold": @(20.0),
                             @"highColorChoice": @(8), @"midColorChoice": @(6), @"lowColorChoice": @(2) });
        }
    } @catch (NSException *e) {}
}

static void VoltResetDefaults(void) {
    @try {
        VoltWriteDict(@{ @"enabled": @YES, @"highThreshold": @(40.0), @"lowThreshold": @(20.0),
                         @"highColorChoice": @(0), @"midColorChoice": @(1), @"lowColorChoice": @(2),
                         @"preset": @(-1), @"voltDebug": @NO, @"safetyDisabled": @NO });
        CFPreferencesSetAppValue(CFSTR("resetDefaults"), kCFBooleanFalse, VOLT_APP);
        CFPreferencesAppSynchronize(VOLT_APP);
    } @catch (NSException *e) {}
}

static void VoltDarwinCallback(CFNotificationCenterRef center, void *observer,
                               CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    @try {
        CFPreferencesAppSynchronize(VOLT_APP);
        VoltApplyPreset();
        if (VoltLooseBool(CFSTR("resetDefaults"), NO)) VoltResetDefaults();
    } @catch (NSException *e) {}
    VoltRefreshStatusBar();
}

#pragma mark - Hooks

// Primary iOS 10-12 hook (iPhone 5s / 6 / 6s legacy UIStatusBar):
// UIStatusBarBatteryPercentItemView renders percentage text into a _UILegibilityImageSet.
static id (*orig_contentsImage)(id, SEL);
static id hook_contentsImage(id self, SEL _cmd) {
    id imgSet = orig_contentsImage ? orig_contentsImage(self, _cmd) : nil;
    if (!imgSet || !VoltIsActive()) return imgSet;
    @try {
        UIColor *col = VoltCurrentColor();
        if (!col) return imgSet;
        UIImage *origImg = nil;
        if ([imgSet respondsToSelector:@selector(image)]) {
            origImg = ((id (*)(id, SEL))objc_msgSend)(imgSet, @selector(image));
        }
        if ([origImg isKindOfClass:[UIImage class]]) {
            UIImage *tinted = VoltTintImage(origImg, col);
            if ([imgSet respondsToSelector:@selector(setImage:)]) {
                ((void (*)(id, SEL, id))objc_msgSend)(imgSet, @selector(setImage:), tinted);
            } else {
                Class legCls = objc_getClass("_UILegibilityImageSet");
                SEL makeSel = sel_registerName("imageFromImage:withShadowImage:");
                if (legCls && [legCls respondsToSelector:makeSel]) {
                    return ((id (*)(id, SEL, id, id))objc_msgSend)((id)legCls, makeSel, tinted, nil);
                }
            }
        }
    } @catch (NSException *e) {
    }
    return imgSet;
}

// Secondary iOS 12 modern status bar hook (_UIStatusBarStringView):
static void (*orig_modernSetTextColor)(id, SEL, UIColor *);
static void hook_modernSetTextColor(id self, SEL _cmd, UIColor *color) {
    if (VoltIsActive() && [self isKindOfClass:[UILabel class]]) {
        @try {
            NSString *txt = [(UILabel *)self text];
            if (txt.length >= 2 && [txt hasSuffix:@"%"]) {
                UIColor *col = VoltCurrentColor();
                if (col) color = col;
            }
        } @catch (NSException *e) {}
    }
    if (orig_modernSetTextColor) orig_modernSetTextColor(self, _cmd, color);
}

__attribute__((constructor)) static void initVolt() {
    NSString *proc = [[NSProcessInfo processInfo] processName] ?: @"";
    if ([proc isEqualToString:@"SpringBoard"] || [proc isEqualToString:@"Preferences"] || [proc isEqualToString:@"VoltSettings"]) {
        CocxaceLog(@"Volt", @"info", @"launch", @"process=%@", proc);
    }
    @autoreleasepool {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        NULL,
                                        VoltDarwinCallback,
                                        CFSTR("com.cocxace.volt/reload"),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);

        Class pctCls = objc_getClass("UIStatusBarBatteryPercentItemView");
        if (pctCls) {
            Method m = class_getInstanceMethod(pctCls, sel_registerName("contentsImage"));
            if (m) {
                orig_contentsImage = (id (*)(id, SEL))method_setImplementation(m, (IMP)hook_contentsImage);
            }
        }

        Class strCls = objc_getClass("_UIStatusBarStringView");
        if (strCls) {
            Method m2 = class_getInstanceMethod(strCls, @selector(setTextColor:));
            if (m2) {
                orig_modernSetTextColor = (void (*)(id, SEL, UIColor *))method_setImplementation(m2, (IMP)hook_modernSetTextColor);
            }
        }

        [[NSNotificationCenter defaultCenter] addObserverForName:UIDeviceBatteryLevelDidChangeNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            VoltRefreshStatusBar();
        }];
    }
}

__attribute__((destructor)) static void cleanupVolt(void) {
    @autoreleasepool {
        NSLog(@"[CocxaceTweak] Volt destructor");
    }
}
