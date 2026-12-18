#import "LuminaPrefs.h"
#import <CoreFoundation/CoreFoundation.h>
#import <os/log.h>
#import "CocxaceLog.h"

#define LUMINA_APP_ID CFSTR("com.cocxace.lumina")
#define LUMINA_RELOAD_NOTIFICATION CFSTR("com.cocxace.lumina/reload")

@implementation LuminaPrefs {
    BOOL _debugEnabled;
}

+ (instancetype)sharedPrefs {
    static LuminaPrefs *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [[self alloc] init];
        s->_debugEnabled = [self boolForKey:@"luminaDebug" defaultValue:NO];
    });
    return s;
}

+ (void)registerDefaults {
    NSDictionary *defs = @{
        @"enabled": @(YES),
        @"opacity": @(0.90),
        @"opacityChoice": @(3),
        @"showDate": @(YES),
        @"preset": @(-1),
        @"resetDefaults": @(NO),
        @"luminaDebug": @(NO),
        @"safetyDisabled": @(NO)
    };
    for (NSString *key in defs) {
        CFTypeRef existing = CFPreferencesCopyAppValue((__bridge CFStringRef)key, LUMINA_APP_ID);
        if (existing == NULL) {
            CFPreferencesSetAppValue((__bridge CFStringRef)key,
                                     (__bridge CFPropertyListRef)defs[key], LUMINA_APP_ID);
        } else {
            CFRelease(existing);
        }
    }
    CFPreferencesAppSynchronize(LUMINA_APP_ID);
}

+ (BOOL)boolForKey:(NSString *)key defaultValue:(BOOL)def {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, LUMINA_APP_ID);
    BOOL result = def;
    if (val) {
        if (CFGetTypeID(val) == CFBooleanGetTypeID()) {
            result = CFBooleanGetValue((CFBooleanRef)val);
        } else if (CFGetTypeID(val) == CFNumberGetTypeID()) {
            NSInteger v = 0;
            CFNumberGetValue((CFNumberRef)val, kCFNumberNSIntegerType, &v);
            result = (v != 0);
        } else if (CFGetTypeID(val) == CFStringGetTypeID()) {
            result = [(__bridge NSString *)val boolValue];
        }
        CFRelease(val);
    }
    return result;
}

+ (NSInteger)integerForKey:(NSString *)key defaultValue:(NSInteger)def {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, LUMINA_APP_ID);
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

+ (CGFloat)floatForKey:(NSString *)key defaultValue:(CGFloat)def {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, LUMINA_APP_ID);
    CGFloat result = def;
    if (val) {
        if (CFGetTypeID(val) == CFNumberGetTypeID()) {
            CFNumberGetValue((CFNumberRef)val, kCFNumberCGFloatType, &result);
        } else if (CFGetTypeID(val) == CFStringGetTypeID()) {
            result = (CGFloat)[(__bridge NSString *)val doubleValue];
        }
        CFRelease(val);
    }
    return result;
}

+ (void)postReloadNotification {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         LUMINA_RELOAD_NOTIFICATION, NULL, NULL, YES);
}

- (BOOL)debugEnabled { return _debugEnabled; }

+ (BOOL)debugEnabled { return [self sharedPrefs].debugEnabled; }

@end
