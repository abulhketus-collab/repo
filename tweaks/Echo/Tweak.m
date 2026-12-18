// Echo — custom carrier text for iOS 10.3.3 - 12.5.8 (com.cocxace.echo)
// v1.2.7: hooks real SBStatusBarStateAggregator methods (_sbCarrierNameForOperator:,
// _displayStringForSIMStatus:, _displayStringForRegistrationStatus:, _updateServiceItem)
// so custom text replaces both active carrier names and "No SIM", with instant live
// Darwin refresh (no respring needed).

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import <CoreFoundation/CoreFoundation.h>
#import "CocxaceLog.h"

#define ECHO_APP_ID CFSTR("com.cocxace.echo")

#pragma mark - Preferences

static BOOL EchoLooseBool(CFStringRef key, BOOL fallback) {
    @try {
        CFTypeRef raw = CFPreferencesCopyAppValue(key, ECHO_APP_ID);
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

static BOOL EchoIsActive(void) {
    if (EchoLooseBool(CFSTR("safetyDisabled"), NO)) return NO;
    return EchoLooseBool(CFSTR("enabled"), YES);
}

static NSString *EchoCarrierText(void) {
    @try {
        CFTypeRef raw = CFPreferencesCopyAppValue(CFSTR("carrierText"), ECHO_APP_ID);
        if (raw == NULL) {
            CFPreferencesSetAppValue(CFSTR("enabled"), kCFBooleanTrue, ECHO_APP_ID);
            CFPreferencesSetAppValue(CFSTR("carrierText"), (__bridge CFStringRef)@"cocxace \u26A1", ECHO_APP_ID);
            CFPreferencesAppSynchronize(ECHO_APP_ID);
            return @"cocxace \u26A1";
        }
        if (CFGetTypeID(raw) == CFStringGetTypeID()) {
            NSString *text = (__bridge_transfer NSString *)raw;
            return (text.length > 0) ? text : @"cocxace \u26A1";
        }
        CFRelease(raw);
        return @"cocxace \u26A1";
    } @catch (NSException *e) {
        CocxaceLog(@"Echo", @"error", @"exception", @"%@", e);
        return @"cocxace \u26A1";
    }
}

static void EchoTriggerStatusBarRefresh(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            Class cls = objc_getClass("SBStatusBarStateAggregator");
            if (!cls || ![cls respondsToSelector:@selector(sharedInstance)]) return;
            id agg = ((id (*)(id, SEL))objc_msgSend)((id)cls, @selector(sharedInstance));
            if (!agg) return;
            SEL updateSel = sel_registerName("_updateServiceItem");
            if ([agg respondsToSelector:updateSel]) {
                ((void (*)(id, SEL))objc_msgSend)(agg, updateSel);
            }
        } @catch (NSException *e) {
            CocxaceLog(@"Echo", @"error", @"refresh", @"%@", e);
        }
    });
}

#pragma mark - Hooks

static id (*orig_carrierForOp)(id, SEL, id);
static id hook_carrierForOp(id self, SEL _cmd, id op) {
    if (EchoIsActive()) {
        NSString *txt = EchoCarrierText();
        if (txt.length > 0) return txt;
    }
    return orig_carrierForOp ? orig_carrierForOp(self, _cmd, op) : nil;
}

static id (*orig_displayForSIM)(id, SEL, id);
static id hook_displayForSIM(id self, SEL _cmd, id simStatus) {
    if (EchoIsActive()) {
        NSString *txt = EchoCarrierText();
        if (txt.length > 0) return txt;
    }
    return orig_displayForSIM ? orig_displayForSIM(self, _cmd, simStatus) : nil;
}

static id (*orig_displayForReg)(id, SEL, int);
static id hook_displayForReg(id self, SEL _cmd, int regStatus) {
    if (EchoIsActive()) {
        NSString *txt = EchoCarrierText();
        if (txt.length > 0) return txt;
    }
    return orig_displayForReg ? orig_displayForReg(self, _cmd, regStatus) : nil;
}

static void (*orig_updateServiceItem)(id, SEL);
static void hook_updateServiceItem(id self, SEL _cmd) {
    if (orig_updateServiceItem) orig_updateServiceItem(self, _cmd);
    if (!EchoIsActive()) return;
    @try {
        NSString *txt = EchoCarrierText();
        if (txt.length > 0) {
            [self setValue:txt forKey:@"_serviceString"];
        }
    } @catch (NSException *e) {
    }
}

static void EchoDarwinCallback(CFNotificationCenterRef center, void *observer,
                               CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    @try {
        CFPreferencesAppSynchronize(ECHO_APP_ID);
        if (EchoLooseBool(CFSTR("resetDefaults"), NO)) {
            CFPreferencesSetAppValue(CFSTR("enabled"), kCFBooleanTrue, ECHO_APP_ID);
            CFPreferencesSetAppValue(CFSTR("carrierText"), (__bridge CFStringRef)@"cocxace \u26A1", ECHO_APP_ID);
            CFPreferencesSetAppValue(CFSTR("resetDefaults"), kCFBooleanFalse, ECHO_APP_ID);
            CFPreferencesSetAppValue(CFSTR("safetyDisabled"), kCFBooleanFalse, ECHO_APP_ID);
            CFPreferencesAppSynchronize(ECHO_APP_ID);
        }
    } @catch (NSException *e) {}
    EchoTriggerStatusBarRefresh();
}

__attribute__((constructor)) static void initEcho() {
    CocxaceLog(@"Echo", @"info", @"launch", @"process=%@", [[NSProcessInfo processInfo] processName]);
    @autoreleasepool {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        NULL,
                                        EchoDarwinCallback,
                                        CFSTR("com.cocxace.echo/reload"),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);

        Class cls = objc_getClass("SBStatusBarStateAggregator");
        if (cls) {
            Method m1 = class_getInstanceMethod(cls, sel_registerName("_sbCarrierNameForOperator:"));
            if (m1) orig_carrierForOp = (id (*)(id, SEL, id))method_setImplementation(m1, (IMP)hook_carrierForOp);

            Method m2 = class_getInstanceMethod(cls, sel_registerName("_displayStringForSIMStatus:"));
            if (m2) orig_displayForSIM = (id (*)(id, SEL, id))method_setImplementation(m2, (IMP)hook_displayForSIM);

            Method m3 = class_getInstanceMethod(cls, sel_registerName("_displayStringForRegistrationStatus:"));
            if (m3) orig_displayForReg = (id (*)(id, SEL, int))method_setImplementation(m3, (IMP)hook_displayForReg);

            Method m4 = class_getInstanceMethod(cls, sel_registerName("_updateServiceItem"));
            if (m4) orig_updateServiceItem = (void (*)(id, SEL))method_setImplementation(m4, (IMP)hook_updateServiceItem);

            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                EchoTriggerStatusBarRefresh();
            });
        } else {
            CocxaceLog(@"Echo", @"error", @"nslog", @"[Tweak Error] Echo: SBStatusBarStateAggregator not found");
        }
    }
}

__attribute__((destructor)) static void cleanupEcho(void) {
    @autoreleasepool {
        NSLog(@"[CocxaceTweak] Echo destructor");
    }
}
