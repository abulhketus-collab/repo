#import "AuraPrefs.h"
#import <CoreFoundation/CoreFoundation.h>

#define AURA_APP_ID CFSTR("com.cocxace.aura")
#define AURA_RELOAD_NOTIFICATION CFSTR("com.cocxace.aura/reload")

@implementation AuraPrefs {
    BOOL _debugEnabled;
}

+ (instancetype)sharedPrefs {
    static AuraPrefs *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [[self alloc] init];
        [self registerDefaults];
        s->_debugEnabled = [self boolForKey:@"auraDebug" defaultValue:NO];
    });
    return s;
}

+ (void)registerDefaults {
    NSDictionary *defs = @{
        @"enabled": @YES,
        @"showSliders": @YES,
        @"trigger": @(0),
        @"action1": @(0),
        @"action2": @(1),
        @"action3": @(2),
        @"action4": @(3),
        @"disableTorch": @NO,
        @"disableCamera": @NO,
        @"disableVoiceMemos": @NO,
        @"disableScreenshot": @NO,
        @"haptics": @YES,
        @"preset": @(-1),
        @"resetDefaults": @NO,
        @"auraDebug": @NO,
        @"safetyDisabled": @NO
    };
    for (NSString *k in defs) {
        CFTypeRef existing = CFPreferencesCopyAppValue((__bridge CFStringRef)k, AURA_APP_ID);
        if (!existing) {
            CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)defs[k], AURA_APP_ID);
        } else {
            CFRelease(existing);
        }
    }
    CFPreferencesAppSynchronize(AURA_APP_ID);
}

+ (BOOL)boolForKey:(NSString *)key defaultValue:(BOOL)def {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, AURA_APP_ID);
    BOOL result = def;
    if (val) {
        if (CFGetTypeID(val) == CFBooleanGetTypeID()) {
            result = CFBooleanGetValue((CFBooleanRef)val);
        } else if (CFGetTypeID(val) == CFNumberGetTypeID()) {
            NSInteger n = 0;
            CFNumberGetValue((CFNumberRef)val, kCFNumberNSIntegerType, &n);
            result = (n != 0);
        } else if (CFGetTypeID(val) == CFStringGetTypeID()) {
            result = [(__bridge NSString *)val boolValue];
        }
        CFRelease(val);
    }
    return result;
}

+ (NSInteger)integerForKey:(NSString *)key defaultValue:(NSInteger)def {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, AURA_APP_ID);
    NSInteger result = def;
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

+ (void)postReloadNotification {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         AURA_RELOAD_NOTIFICATION, NULL, NULL, YES);
}

- (BOOL)debugEnabled { return _debugEnabled; }

@end
