#import "GlintPrefs.h"
#import <CoreFoundation/CoreFoundation.h>
#import <os/log.h>
#import "CocxaceLog.h"

#define GLINT_APP_ID CFSTR("com.cocxace.glint")
#define GLINT_PREFS_VERSION 5
#define GLINT_RELOAD_NOTIFICATION CFSTR("com.cocxace.glint/reload")

#define GlintLog(fmt, ...) \
    do { if ([GlintPrefs debugEnabled]) \
        NSLog(@"[GlintPrefs] %@: " fmt, @(__PRETTY_FUNCTION__), ##__VA_ARGS__); } while (0)

static void (^gGlintReloadBlock)(void) = nil;
static BOOL gGlintReloadObserverInstalled = NO;

static void GlintReloadCallback(CFNotificationCenterRef center, void *observer,
                                CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    void (^block)(void) = gGlintReloadBlock;
    if (block) block();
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
        // Migrate the prefs that already exist BEFORE writing defaults, so a
        // stale prefsVersion/safetyDisabled from an older build is seen and
        // repaired instead of being masked by registerDefaults.
        [self migratePrefsIfNeeded];
        [self registerDefaults];
    });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        CFTypeRef ver = CFPreferencesCopyAppValue(CFSTR("prefsVersion"), GLINT_APP_ID);
        if (ver && CFGetTypeID(ver) == CFNumberGetTypeID()) {
            CFNumberGetValue((CFNumberRef)ver, kCFNumberNSIntegerType, &_prefsVersion);
        }
        if (ver) CFRelease(ver);

        CFTypeRef dbg = CFPreferencesCopyAppValue(CFSTR("glintDebug"), GLINT_APP_ID);
        if (dbg && CFGetTypeID(dbg) == CFBooleanGetTypeID()) {
            _debugEnabled = CFBooleanGetValue((CFBooleanRef)dbg);
        }
        if (dbg) CFRelease(dbg);
    }
    return self;
}

+ (void)registerDefaults {
    NSDictionary *defs = @{
        @"enableGlint": @(YES),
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

// v5: fixes the migration ordering bug from 1.2.9 (defaults were written before
// the stored version was read, so a stale safetyDisabled=YES survived and the
// startup hook returned before the island was ever created). Older prefs may
// also lack glintIOS10Enabled. Migrate once: clear the auto-set kill switch,
// enable the iOS 10 path and stamp the new version.
+ (void)migratePrefsIfNeeded {
    NSInteger ver = 0;
    CFTypeRef val = CFPreferencesCopyAppValue(CFSTR("prefsVersion"), GLINT_APP_ID);
    if (val && CFGetTypeID(val) == CFNumberGetTypeID()) {
        CFNumberGetValue((CFNumberRef)val, kCFNumberNSIntegerType, &ver);
    }
    if (val) CFRelease(val);

    if (ver < GLINT_PREFS_VERSION) {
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
    if (val && CFGetTypeID(val) == CFBooleanGetTypeID()) result = CFBooleanGetValue((CFBooleanRef)val);
    if (val) CFRelease(val);
    return result;
}

+ (NSInteger)integerForKey:(NSString *)key defaultValue:(NSInteger)def {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, GLINT_APP_ID);
    NSInteger result = def;
    if (val && CFGetTypeID(val) == CFNumberGetTypeID()) CFNumberGetValue((CFNumberRef)val, kCFNumberNSIntegerType, &result);
    if (val) CFRelease(val);
    return result;
}

+ (CGFloat)floatForKey:(NSString *)key defaultValue:(CGFloat)def {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, GLINT_APP_ID);
    CGFloat result = def;
    if (val && CFGetTypeID(val) == CFNumberGetTypeID()) CFNumberGetValue((CFNumberRef)val, kCFNumberCGFloatType, &result);
    if (val) CFRelease(val);
    return result;
}

+ (NSString *)stringForKey:(NSString *)key defaultValue:(NSString *)def {
    CFTypeRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, GLINT_APP_ID);
    NSString *result = def;
    if (val && CFGetTypeID(val) == CFStringGetTypeID()) result = (__bridge NSString *)val;
    if (val) CFRelease(val);
    return result ? result : def;
}

+ (void)postReloadNotification {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         GLINT_RELOAD_NOTIFICATION, NULL, NULL, YES);
}

+ (void)installDarwinReloadObserver:(void (^)(void))block {
    gGlintReloadBlock = block ? [block copy] : nil;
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
