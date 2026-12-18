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

#define GlintSMLog(fmt, ...) \
    do { if ([GlintPrefs debugEnabled]) \
        NSLog(@"[GlintSM] %@: " fmt, @(__PRETTY_FUNCTION__), ##__VA_ARGS__); } while(0)

static NSString *gLastNotifKey = nil;
static NSTimeInterval gLastNotifAt = 0;

// Vector-drawn icons for iOS 10-12 (SF Symbols do not exist before iOS 13).
static UIImage *GlintDrawBadgeIcon(NSString *kind, UIColor *bgColor) {
    CGSize sz = CGSizeMake(44.0, 44.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, [UIScreen mainScreen].scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) {
        UIGraphicsEndImageContext();
        return nil;
    }

    UIBezierPath *bg = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, sz.width, sz.height) cornerRadius:11.0];
    [bgColor setFill];
    [bg fill];

    [[UIColor whiteColor] setFill];
    [[UIColor whiteColor] setStroke];
    CGContextSetLineWidth(ctx, 2.4);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);

    if ([kind isEqualToString:@"bolt"]) {
        UIBezierPath *p = [UIBezierPath bezierPath];
        [p moveToPoint:CGPointMake(24.0, 8.0)];
        [p addLineToPoint:CGPointMake(13.0, 24.0)];
        [p addLineToPoint:CGPointMake(21.0, 24.0)];
        [p addLineToPoint:CGPointMake(19.0, 36.0)];
        [p addLineToPoint:CGPointMake(31.0, 19.0)];
        [p addLineToPoint:CGPointMake(23.0, 19.0)];
        [p closePath];
        [p fill];
    } else if ([kind isEqualToString:@"torch"]) {
        // Flashlight beam + body
        UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(18.0, 20.0, 8.0, 16.0) cornerRadius:2.5];
        [body fill];
        UIBezierPath *head = [UIBezierPath bezierPath];
        [head moveToPoint:CGPointMake(15.0, 14.0)];
        [head addLineToPoint:CGPointMake(29.0, 14.0)];
        [head addLineToPoint:CGPointMake(26.0, 20.0)];
        [head addLineToPoint:CGPointMake(18.0, 20.0)];
        [head closePath];
        [head fill];
        CGContextMoveToPoint(ctx, 22.0, 7.0); CGContextAddLineToPoint(ctx, 22.0, 11.0);
        CGContextMoveToPoint(ctx, 13.0, 9.0); CGContextAddLineToPoint(ctx, 16.0, 12.0);
        CGContextMoveToPoint(ctx, 31.0, 9.0); CGContextAddLineToPoint(ctx, 28.0, 12.0);
        CGContextStrokePath(ctx);
    } else if ([kind isEqualToString:@"timer"]) {
        UIBezierPath *circle = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(11.0, 13.0, 22.0, 22.0)];
        circle.lineWidth = 2.4;
        [circle stroke];
        CGContextMoveToPoint(ctx, 18.0, 9.0); CGContextAddLineToPoint(ctx, 26.0, 9.0);
        CGContextMoveToPoint(ctx, 22.0, 24.0); CGContextAddLineToPoint(ctx, 22.0, 17.5);
        CGContextMoveToPoint(ctx, 22.0, 24.0); CGContextAddLineToPoint(ctx, 27.5, 24.0);
        CGContextStrokePath(ctx);
    } else if ([kind isEqualToString:@"music"]) {
        UIBezierPath *note = [UIBezierPath bezierPath];
        [note moveToPoint:CGPointMake(18.0, 29.0)];
        [note addLineToPoint:CGPointMake(18.0, 14.0)];
        [note addLineToPoint:CGPointMake(30.0, 11.0)];
        [note addLineToPoint:CGPointMake(30.0, 26.0)];
        note.lineWidth = 2.5;
        [note stroke];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(12.0, 26.0, 7.5, 6.0)] fill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(24.0, 23.0, 7.5, 6.0)] fill];
    } else {
        // Notification bell
        UIBezierPath *bell = [UIBezierPath bezierPath];
        [bell moveToPoint:CGPointMake(12.0, 29.0)];
        [bell addLineToPoint:CGPointMake(32.0, 29.0)];
        [bell addCurveToPoint:CGPointMake(22.0, 11.0) controlPoint1:CGPointMake(29.0, 25.0) controlPoint2:CGPointMake(29.0, 11.0)];
        [bell addCurveToPoint:CGPointMake(12.0, 29.0) controlPoint1:CGPointMake(15.0, 11.0) controlPoint2:CGPointMake(15.0, 25.0)];
        [bell closePath];
        [bell fill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(19.0, 31.0, 6.0, 4.0)] fill];
    }

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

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
    if ([GlintPrefs boolForKey:@"safetyDisabled" defaultValue:NO]) return;
    GlintSMLog(@"setupIfEnabled");
    [[GlintWindow sharedWindow] updatePosition];
    [[GlintWindow sharedWindow] showState:self.topState animated:NO];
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

        if (!title.length && !body.length && !subtitle.length && !sectionID.length) return;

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
        s.icon = icon ?: [self iconForBundleID:sectionID] ?: GlintDrawBadgeIcon(@"bell", [UIColor colorWithRed:0.20 green:0.52 blue:1.0 alpha:1.0]);
        [self addState:s];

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
    if (!bundleID.length) return nil;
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
    if (!bundleID.length) return NO;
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

    UIImage *fallbackMusic = GlintDrawBadgeIcon(@"music", [UIColor colorWithRed:0.95 green:0.22 blue:0.35 alpha:1.0]);
    if ([GlintPrefs boolForKey:@"glintShowArtwork" defaultValue:YES]) {
        UIImage *art = nil;
        id rawArt = info[@"artwork"];
        if ([rawArt isKindOfClass:[UIImage class]]) art = rawArt;
        s.icon = art ?: [self iconForBundleID:clientBundle] ?: fallbackMusic;
    } else {
        s.icon = [self iconForBundleID:clientBundle] ?: fallbackMusic;
    }
    [self addState:s];
}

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
    s.subtitle = @"Timer running";
    s.persistent = YES;
    s.icon = GlintDrawBadgeIcon(@"timer", [UIColor colorWithRed:1.0 green:0.58 blue:0.08 alpha:1.0]);
    s.timestamp = CACurrentMediaTime();
    [self addState:s];
}

- (void)timerDidFinish {
    if (![GlintPrefs boolForKey:@"glintShowTimer" defaultValue:YES]) return;
    GlintState *s = [[GlintState alloc] initWithType:GlintStateTimer
                                                    key:@"timer-finished"
                                                priority:GlintStateTimer];
    s.title = @"Timer Finished";
    s.subtitle = @"Time is up";
    s.persistent = NO;
    s.icon = GlintDrawBadgeIcon(@"timer", [UIColor colorWithRed:1.0 green:0.30 blue:0.20 alpha:1.0]);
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
    s.subtitle = (capacity >= 0.f) ? [NSString stringWithFormat:@"%.0f%%", capacity] : @"Connected";
    s.persistent = YES;
    s.icon = GlintDrawBadgeIcon(@"bolt", [UIColor colorWithRed:0.18 green:0.82 blue:0.38 alpha:1.0]);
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
    s.icon = GlintDrawBadgeIcon(@"torch", [UIColor colorWithRed:0.95 green:0.74 blue:0.08 alpha:1.0]);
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
