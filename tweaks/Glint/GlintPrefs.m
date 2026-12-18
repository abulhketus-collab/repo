#import "GlintPrefs.h"
#import <CoreFoundation/CoreFoundation.h>
#import <os/log.h>
#import "CocxaceLog.h"

#define GLINT_APP_ID CFSTR("com.cocxace.glint")
#define GLINT_PREFS_VERSION 6
#define GLINT_RELOAD_NOTIFICATION CFSTR("com.cocxace.glint/reload")

static NSMutableArray<void (^)(void)> *gGlintReloadBlocks = nil;
static BOOL gGlintReloadObserverInstalled = NO;

static void GlintReloadCallback(CFNotificationCenterRef center, void *observer,
                                CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    CFPreferencesAppSynchronize(GLINT_APP_ID);
    NSArray *blocks = [gGlintReloadBlocks copy];
    for (void (^block)(void) in blocks) {
        if (block) block();
    }
}

@implementation GlintPrefs {
    BOOL _debugEnabled;
    NSInteger _prefsVersion;
}

+ (instancetype)sharedPrefs {
    static GlintPrefs *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [[self alloc] init];
        [self migratePrefsIfNeeded];
        [self registerDefaults];
    });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        _prefsVersion = [GlintPrefs integerForKey:@"prefsVersion" defaultValue:0];
        _debugEnabled = [GlintPrefs boolForKey:@"glintDebug" defaultValue:NO];
    }
    return self;
}

+ (void)registerDefaults {
    NSDictionary *defs = @{
        @"enableGlint": @(YES),
        @"glintAlwaysShowPill": @(YES),
        @"glintShowNotifications": @(YES),
        @"glintShowCharging": @(YES),
        @"glintShowMusic": @(YES),
        @"glintShowTorch": @(YES),
        @"glintShowTimer": @(YES),
        @"glintShowArtwork": @(YES),
        @"glintBeatPulse": @(YES),
        @"glintGlowEnabled": @(YES),
        @"glintGlowStrength": @(55.f),
        @"glintGlowRadius": @(14.f),
        @"glintGlowSpeed": @(5.f),
        @"glintGlowHue": @(190.f),
        @"glintGlowHue2": @(258.f),
        @"glintGlowRainbow": @(NO),
        @"glintGlowBlink": @(NO),
        @"glintPosition": @"top",
        @"glintCornerRadius": @(16.f),
        @"glintExpandedHeight": @(140.f),
        @"glintSpringStiffness": @(200.f),
        @"glintSpringDamping": @(18.f),
        @"glintAutoCollapseDelay": @(4.f),
        @"glintHapticOnTap": @(YES),
        @"glintDebug": @(NO),
        @"glintIOS10Enabled": @(YES),
        @"safetyDisabled": @(NO)
    };
    for (NSString *key in defs) {
        CFTypeRef existing = CFPreferencesCopyAppValue((__bridge CFStringRef)key, GLINT_APP_ID);
        if (existing == NULL) {
            CFPreferencesSetAppValue((__bridge CFStringRef)key,
                                     (__bridge CFPropertyListRef)defs[key], GLINT_APP_ID);
        } else {
            CFRelease(existing);
        }
    }
    CFPreferencesAppSynchronize(GLINT_APP_ID);
}

+ (void)migratePrefsIfNeeded {
    NSInteger ver = [self integerForKey:@"prefsVersion" defaultValue:0];
    if (ver < GLINT_PREFS_VERSION) {
        CFPreferencesSetAppValue(CFSTR("enableGlint"), kCFBooleanTrue, GLINT_APP_ID);
        CFPreferencesSetAppValue(CFSTR("glintAlwaysShowPill"), kCFBooleanTrue, GLINT_APP_ID);
        CFPreferencesSetAppValue(CFSTR("glintIOS10Enabled"), kCFBooleanTrue, GLINT_APP_ID);
        CFPreferencesSetAppValue(CFSTR("safetyDisabled"), kCFBooleanFalse, GLINT_APP_ID);
        CFPreferencesSetAppValue(CFSTR("prefsVersion"), (__bridge CFPropertyListRef)@(GLINT_PREFS_VERSION), GLINT_APP_ID);
        CFPreferencesAppSynchronize(GLINT_APP_ID);
        NSLog(@"[GlintPrefs] migrated prefs from %ld to %d", (long)ver, GLINT_PREFS_VERSION);
    }
}

+ (void)setBool:(BOOL)value forKey:(NSString *)key {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, value ? kCFBooleanTrue : kCFBooleanFalse, GLINT_APP_ID);
    CFPreferencesAppSynchronize(GLINT_APP_ID);
    [self postReloadNotification];
}

+ (void)setInteger:(NSInteger)value forKey:(NSString *)key {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(value), GLINT_APP_ID);
    CFPreferencesAppSynchronize(GLINT_APP_ID);
    [self postReloadNotification];
}

+ (void)setFloat:(CGFloat)value forKey:(NSString *)key {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(value), GLINT_APP_ID);
    CFPreferencesAppSynchronize(GLINT_APP_ID);
    [self postReloadNotification];
}

+ (void)setString:(NSString *)value forKey:(NSString *)key {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)value, GLINT_APP_ID);
    CFPreferencesAppSynchronize(GLINT_APP_ID);
    [self postReloadNotification];
}

+ (BOOL)boolForKey:(NSString *)key defaultValue:(BOOL)def {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, GLINT_APP_ID);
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
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, GLINT_APP_ID);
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
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, GLINT_APP_ID);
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

+ (NSString *)stringForKey:(NSString *)key defaultValue:(NSString *)def {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, GLINT_APP_ID);
    if (val) {
        if (CFGetTypeID(val) == CFStringGetTypeID()) {
            NSString *s = (__bridge_transfer NSString *)val;
            return s.length ? s : def;
        }
        CFRelease(val);
    }
    return def;
}

+ (void)postReloadNotification {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         GLINT_RELOAD_NOTIFICATION, NULL, NULL, YES);
}

+ (void)installDarwinReloadObserver:(void (^)(void))block {
    if (!gGlintReloadBlocks) gGlintReloadBlocks = [NSMutableArray array];
    if (block) [gGlintReloadBlocks addObject:[block copy]];
    if (gGlintReloadObserverInstalled) return;
    gGlintReloadObserverInstalled = YES;
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                    NULL,
                                    GlintReloadCallback,
                                    GLINT_RELOAD_NOTIFICATION,
                                    NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
}

- (BOOL)debugEnabled { return _debugEnabled; }
- (NSInteger)prefsVersion { return _prefsVersion; }

+ (BOOL)debugEnabled { return [self sharedPrefs].debugEnabled; }
+ (NSInteger)prefsVersion { return [self sharedPrefs].prefsVersion; }

@end
