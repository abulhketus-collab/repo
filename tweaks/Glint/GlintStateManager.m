#import "GlintStateManager.h"
#import "GlintPrefs.h"
#import "GlintWindow.h"
#import "GlintTimerModule.h"
#import "GlintMediaObserver.h"
#import "GlintPowerObserver.h"
#import "GlintTorchObserver.h"
#import <os/log.h>
#import <math.h>
#import "CocxaceLog.h"

NSString *const GlintStateDidChangeNotification = @"GlintStateDidChangeNotification";

static const char *kGlintLog = "GlintStateManager";

#define GlintSMLog(fmt, ...) \
    do { if ([GlintPrefs debugEnabled]) \
        NSLog(@"[GlintSM] %@: " fmt, @(__PRETTY_FUNCTION__), ##__VA_ARGS__); } while(0)

// Дедупликация уведомлений: одно и то же приложение не спамит чаще 1 раза в 2 сек
static NSString *gLastNotifKey = nil;
static NSTimeInterval gLastNotifAt = 0;

// iOS 10 SBBulletinBannerItem wraps the real BBBulletin in seedBulletin;
// iOS 12 _presentBulletin: passes the bulletin itself. KVC lookups can throw
// NSUnknownKeyException on objects that lack the ivar/property, so wrap them.
static id GlintSMSafeValue(id obj, NSString *key) {
    if (!obj || !key) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (NSException *e) {
        return nil;
    }
}

static NSString *GlintSMString(id obj, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        id v = GlintSMSafeValue(obj, key);
        if ([v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0) {
            return (NSString *)v;
        }
    }
    return nil;
}

static id GlintSMSeedOf(id bulletin) {
    if (!bulletin) return nil;
    id seed = GlintSMSafeValue(bulletin, @"seedBulletin");
    if (!seed) seed = GlintSMSafeValue(bulletin, @"_seedBulletin");
    if (!seed) seed = GlintSMSafeValue(bulletin, @"bulletin");
    return seed;
}

@implementation GlintStateManager {
    NSMutableOrderedSet<GlintState *> *_states;
    dispatch_queue_t _queue;
}

+ (instancetype)sharedManager {
    static GlintStateManager *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [[self alloc] init];
    });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        _states = [NSMutableOrderedSet orderedSet];
        _queue = dispatch_queue_create("com.cocxace.glint.state", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (void)setupIfEnabled {
    if (![GlintPrefs boolForKey:@"enableGlint" defaultValue:YES]) return;
    GlintSMLog(@"setupIfEnabled");
    [[GlintWindow sharedWindow] updatePosition];
}

- (void)tearDown {
    GlintSMLog(@"tearDown");
    [self removeAllStates];
    [[GlintWindow sharedWindow] destroy];
}

- (void)addState:(GlintState *)state {
    if (!state) return;
    dispatch_sync(_queue, ^{
        NSUInteger idx = [_states indexOfObjectPassingTest:^BOOL(GlintState *s, NSUInteger i, BOOL *stop) {
            return [s.key isEqualToString:state.key];
        }];
        if (idx != NSNotFound) [_states removeObjectAtIndex:idx];
        [_states addObject:state];
        [_states sortUsingComparator:^NSComparisonResult(GlintState *a, GlintState *b) {
            if (a.priority != b.priority) return (b.priority > a.priority) ? NSOrderedDescending : NSOrderedAscending;
            return NSOrderedSame;
        }];
    });
    dispatch_async(dispatch_get_main_queue(), ^{
        [[GlintWindow sharedWindow] showState:self.topState animated:YES];
        [[NSNotificationCenter defaultCenter] postNotificationName:GlintStateDidChangeNotification object:self];
    });
}

- (void)removeStateWithKey:(NSString *)key {
    dispatch_sync(_queue, ^{
        NSUInteger idx = [_states indexOfObjectPassingTest:^BOOL(GlintState *s, NSUInteger i, BOOL *stop) {
            return [s.key isEqualToString:key];
        }];
        if (idx != NSNotFound) [_states removeObjectAtIndex:idx];
    });
    dispatch_async(dispatch_get_main_queue(), ^{
        [[GlintWindow sharedWindow] showState:self.topState animated:YES];
    });
}

- (GlintState *)topState {
    __block GlintState *top = nil;
    dispatch_sync(_queue, ^{ top = [_states firstObject]; });
    return top;
}

- (NSArray<GlintState *> *)allStates {
    __block NSArray *arr = nil;
    dispatch_sync(_queue, ^{ arr = [_states copy]; });
    return arr;
}

+ (NSString *)notificationKeyForBulletin:(id)bulletin {
    if (!bulletin) return nil;
    id seed = GlintSMSeedOf(bulletin);
    NSString *sectionID = GlintSMString(bulletin, @[@"sectionID"]);
    if (!sectionID) sectionID = GlintSMString(seed, @[@"sectionID"]);
    if (!sectionID) sectionID = GlintSMString(bulletin, @[@"bulletinID"]);
    if (!sectionID) sectionID = GlintSMString(seed, @[@"bulletinID"]);
    if (!sectionID) return nil;
    return [NSString stringWithFormat:@"notif:%@", sectionID];
}

- (void)addNotificationBulletin:(id)bulletin {
    if (!bulletin) return;
    if (![GlintPrefs boolForKey:@"glintShowNotifications" defaultValue:YES]) return;
    @try {
        id seed = GlintSMSeedOf(bulletin);
        NSString *title = GlintSMString(bulletin, @[@"title"]);
        if (!title) title = GlintSMString(seed, @[@"title"]);
        NSString *body = GlintSMString(bulletin, @[@"message", @"body"]);
        if (!body) body = GlintSMString(seed, @[@"message", @"body"]);
        NSString *subtitle = GlintSMString(bulletin, @[@"subtitle"]);
        if (!subtitle) subtitle = GlintSMString(seed, @[@"subtitle"]);

        NSString *sectionID = GlintSMString(bulletin, @[@"sectionID"]);
        if (!sectionID) sectionID = GlintSMString(seed, @[@"sectionID"]);
        if (!sectionID) sectionID = GlintSMString(bulletin, @[@"bulletinID"]);
        if (!sectionID) sectionID = GlintSMString(seed, @[@"bulletinID"]);

        // Not a notification bulletin (stray banner view or unknown object).
        if (!title.length && !body.length && !subtitle.length && !sectionID.length) return;

        // Дедупликация: не показывать одно и то же уведомление от того же приложения чаще раза в 2 секунды
        NSString *dedupKey = [NSString stringWithFormat:@"notif:%@", sectionID ?: @"unknown"];
        NSTimeInterval now = CACurrentMediaTime();
        if ([dedupKey isEqualToString:gLastNotifKey] && (now - gLastNotifAt) < 2.0) {
            return;
        }
        gLastNotifKey = dedupKey;
        gLastNotifAt = now;

        NSString *displayTitle = title;
        NSString *displayBody = body.length ? body : subtitle;
        if (!displayTitle.length) {
            displayTitle = subtitle.length ? subtitle : @"Notification";
            displayBody = body;
        }

        id rawIcon = GlintSMSafeValue(bulletin, @"iconImage");
        if (![rawIcon isKindOfClass:[UIImage class]]) rawIcon = GlintSMSafeValue(seed, @"iconImage");
        UIImage *icon = [rawIcon isKindOfClass:[UIImage class]] ? (UIImage *)rawIcon : nil;

        GlintState *s = [[GlintState alloc] initWithType:GlintStateNotification
                                                       key:dedupKey
                                                    priority:GlintStateNotification];
        s.title = displayTitle;
        s.subtitle = displayBody ?: @"";
        s.bundleID = sectionID ?: @"";
        s.timestamp = now;
        s.icon = icon ?: [self iconForBundleID:sectionID];
        [self addState:s];

        // Auto-expiry: the island must not keep a notification on screen after
        // the native banner is gone. The timestamp guards against removing a
        // newer notification that reuses the same section key.
        NSString *expireKey = [dedupKey copy];
        NSTimeInterval stamp = now;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[GlintStateManager sharedManager] expireNotificationWithKey:expireKey timestamp:stamp];
        });
    } @catch (NSException *e) {
        GlintSMLog(@"parse bulletin failed: %@", e);
    }
}

- (void)removeNotificationWithSectionID:(NSString *)sectionID {
    [self removeStateWithKey:sectionID ? [NSString stringWithFormat:@"notif:%@", sectionID] : @"notif:unknown"];
}

- (void)removeNotificationForBulletin:(id)bulletin {
    NSString *key = [GlintStateManager notificationKeyForBulletin:bulletin];
    if (key.length > 0) {
        [self removeStateWithKey:key];
    } else {
        [self removeStatesOfType:GlintStateNotification];
    }
}

- (void)expireNotificationWithKey:(NSString *)key timestamp:(NSTimeInterval)timestamp {
    if (!key.length) return;
    __block BOOL removed = NO;
    dispatch_sync(_queue, ^{
        NSUInteger idx = [_states indexOfObjectPassingTest:^BOOL(GlintState *s, NSUInteger i, BOOL *stop) {
            return s.type == GlintStateNotification &&
                   [s.key isEqualToString:key] &&
                   fabs(s.timestamp - timestamp) < 0.002;
        }];
        if (idx != NSNotFound) {
            [_states removeObjectAtIndex:idx];
            removed = YES;
        }
    });
    if (removed) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[GlintWindow sharedWindow] showState:self.topState animated:YES];
        });
    }
}

- (UIImage *)iconForBundleID:(NSString *)bundleID {
    if (!bundleID) return nil;
    Class uiImage = NSClassFromString(@"UIImage");
    if ([uiImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:scale:)]) {
        UIImage *img = [uiImage performSelector:@selector(_applicationIconImageForBundleIdentifier:scale:)
                                  withObject:bundleID
                                  withObject:@(UIScreen.mainScreen.scale)];
        if (img) return img;
    }
    return nil;
}

- (BOOL)openBundleID:(NSString *)bundleID {
    if (!bundleID) return NO;
    Class ws = NSClassFromString(@"LSApplicationWorkspace");
    if (!ws || ![ws respondsToSelector:@selector(defaultWorkspace)]) return NO;
    id workspace = [ws performSelector:@selector(defaultWorkspace)];
    SEL sel = @selector(openApplicationWithBundleID:);
    if ([workspace respondsToSelector:sel]) {
        @try {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            [workspace performSelector:sel withObject:bundleID];
#pragma clang diagnostic pop
            return YES;
        } @catch (NSException *e) {
            GlintSMLog(@"open app failed: %@", e);
        }
    }
    return NO;
}

- (void)updateMusicState {
    if (![GlintPrefs boolForKey:@"glintShowMusic" defaultValue:YES]) {
        [self removeStatesOfType:GlintStateMusic];
        return;
    }
    NSDictionary *info = [GlintMediaObserver currentNowPlayingInfo];
    if (!info) {
        [self removeStatesOfType:GlintStateMusic];
        return;
    }
    NSString *title = info[@"title"];
    NSString *artist = info[@"artist"];
    NSString *clientBundle = info[@"bundleID"];
    if (!title || title.length == 0) {
        [self removeStatesOfType:GlintStateMusic];
        return;
    }
    GlintState *s = [[GlintState alloc] initWithType:GlintStateMusic
                                                   key:[NSString stringWithFormat:@"music:%@", clientBundle ?: @"unknown"]
                                                priority:GlintStateMusic];
    s.title = title;
    s.subtitle = artist ?: @"";
    s.bundleID = clientBundle ?: @"";
    id playingValue = info[@"playing"];
    s.isPlaying = playingValue ? [playingValue boolValue] : YES;
    s.timestamp = CACurrentMediaTime();
    // v1.2.3: album artwork from MediaRemote (works for Safari web audio too),
    // falling back to the app icon
    if ([GlintPrefs boolForKey:@"glintShowArtwork" defaultValue:YES]) {
        UIImage *art = nil;
        id rawArt = info[@"artwork"];
        if ([rawArt isKindOfClass:[UIImage class]]) art = rawArt;
        s.icon = art ?: [self iconForBundleID:clientBundle];
    } else {
        s.icon = [self iconForBundleID:clientBundle];
    }
    [self addState:s];
}

// v1.2.3: mirror the native Clock countdown in the island (timer near the clock)
- (void)updateTimerState {
    if (![GlintPrefs boolForKey:@"glintShowTimer" defaultValue:YES]) {
        [self removeStatesOfType:GlintStateTimer];
        return;
    }
    NSInteger remaining = [GlintTimerModule remainingSeconds];
    if (remaining <= 0) {
        [self removeStatesOfType:GlintStateTimer];
        return;
    }
    NSInteger mm = remaining / 60;
    NSInteger ss = remaining % 60;
    NSString *clock = [NSString stringWithFormat:@"%02ld:%02ld", (long)mm, (long)ss];
    GlintState *s = [[GlintState alloc] initWithType:GlintStateTimer
                                                    key:@"timer"
                                                priority:GlintStateTimer];
    s.title = [NSString stringWithFormat:@"⏱ %@", clock];
    s.subtitle = @"Countdown running";
    s.persistent = YES;
    s.timestamp = CACurrentMediaTime();
    [self addState:s];
}

- (void)timerDidFinish {
    if (![GlintPrefs boolForKey:@"glintShowTimer" defaultValue:YES]) return;
    GlintState *s = [[GlintState alloc] initWithType:GlintStateTimer
                                                    key:@"timer-finished"
                                                priority:GlintStateTimer];
    s.title = @"⏱ Timer Finished";
    s.subtitle = @"Time is up";
    s.persistent = NO;
    s.timestamp = CACurrentMediaTime();
    [self addState:s];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [[GlintStateManager sharedManager] removeStateWithKey:@"timer-finished"];
    });
}

- (void)updatePowerState {
    if (![GlintPrefs boolForKey:@"glintShowCharging" defaultValue:YES]) {
        [self removeStatesOfType:GlintStateCharging];
        return;
    }
    if (![GlintPowerObserver isCharging]) {
        [self removeStatesOfType:GlintStateCharging];
        return;
    }
    CGFloat capacity = [GlintPowerObserver currentCapacity];
    GlintState *s = [[GlintState alloc] initWithType:GlintStateCharging
                                                 key:@"charging"
                                              priority:GlintStateCharging];
    s.title = @"Charging";
    s.subtitle = [NSString stringWithFormat:@"%.0f%%", capacity];
    s.persistent = YES;
    s.icon = [UIImage imageNamed:@"bolt"];
    [self addState:s];
}

- (void)updateTorchState {
    if (![GlintPrefs boolForKey:@"glintShowTorch" defaultValue:YES]) {
        [self removeStatesOfType:GlintStateTorch];
        return;
    }
    if (![GlintTorchObserver isTorchOn]) {
        [self removeStatesOfType:GlintStateTorch];
        return;
    }
    GlintState *s = [[GlintState alloc] initWithType:GlintStateTorch
                                                 key:@"torch"
                                              priority:GlintStateTorch];
    s.title = @"Flashlight";
    s.subtitle = @"On";
    s.persistent = YES;
    s.icon = [UIImage imageNamed:@"flashlight.on"];
    [self addState:s];
}

- (void)removeStatesOfType:(GlintStateType)type {
    dispatch_sync(_queue, ^{
        NSMutableIndexSet *toRemove = [NSMutableIndexSet indexSet];
        [_states enumerateObjectsUsingBlock:^(GlintState *s, NSUInteger idx, BOOL *stop) {
            if (s.type == type) [toRemove addIndex:idx];
        }];
        [_states removeObjectsAtIndexes:toRemove];
    });
    dispatch_async(dispatch_get_main_queue(), ^{
        [[GlintWindow sharedWindow] showState:self.topState animated:YES];
    });
}

- (void)removeAllStates {
    [self removeStatesOfType:GlintStateNotification];
    [self removeStatesOfType:GlintStateMusic];
    [self removeStatesOfType:GlintStateCharging];
    [self removeStatesOfType:GlintStateTorch];
    [self removeStatesOfType:GlintStateTimer];
}

@end
