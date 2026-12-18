#import "AB12Prefs.h"
#import "AB12Common.h"
#import <CoreFoundation/CoreFoundation.h>
#import <os/log.h>
#import "CocxaceLog.h"

#define AB12_APP_ID CFSTR("com.cocxace.actionbutton12")
#define AB12_PREFS_VERSION 3

@implementation AB12Prefs {
    BOOL _debugEnabled;
    NSInteger _prefsVersion;
}

+ (instancetype)sharedPrefs {
    static AB12Prefs *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [[self alloc] init];
        [self registerDefaults];
    });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        _prefsVersion = [AB12Prefs integerForKey:@"prefsVersion" defaultValue:AB12_PREFS_VERSION];
        _debugEnabled = [AB12Prefs boolForKey:@"actionbutton12Debug" defaultValue:NO];
    }
    return self;
}

+ (void)registerDefaults {
    NSDictionary *defs = @{
        @"prefsVersion": @(AB12_PREFS_VERSION),
        @"enabled": @(YES),
        @"showSliders": @(YES),
        @"trigger": @(0),
        @"action1": @(0),
        @"action2": @(1),
        @"action3": @(2),
        @"action4": @(3),
        @"disableTorch": @(NO),
        @"disableCamera": @(NO),
        @"disableVoiceMemos": @(NO),
        @"disableScreenshot": @(NO),
        @"disableWiFi": @(NO),
        @"disableBluetooth": @(NO),
        @"haptics": @(YES),
        @"preset": @(-1),
        @"resetDefaults": @(NO),
        @"actionbutton12Debug": @(NO),
        @"safetyDisabled": @(NO)
    };
    for (NSString *key in defs) {
        CFTypeRef existing = CFPreferencesCopyAppValue((__bridge CFStringRef)key, AB12_APP_ID);
        if (existing == NULL) {
            CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)defs[key], AB12_APP_ID);
        } else {
            CFRelease(existing);
        }
    }
    CFPreferencesAppSynchronize(AB12_APP_ID);
}

+ (BOOL)boolForKey:(NSString *)key defaultValue:(BOOL)def {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, AB12_APP_ID);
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
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, AB12_APP_ID);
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

+ (void)setBool:(BOOL)value forKey:(NSString *)key {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, value ? kCFBooleanTrue : kCFBooleanFalse, AB12_APP_ID);
    CFPreferencesAppSynchronize(AB12_APP_ID);
}

+ (void)setInteger:(NSInteger)value forKey:(NSString *)key {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(value), AB12_APP_ID);
    CFPreferencesAppSynchronize(AB12_APP_ID);
}

+ (void)postReloadNotification {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.cocxace.actionbutton12/reload"), NULL, NULL, YES);
}

- (BOOL)debugEnabled { return _debugEnabled; }
- (NSInteger)prefsVersion { return _prefsVersion; }

@end
