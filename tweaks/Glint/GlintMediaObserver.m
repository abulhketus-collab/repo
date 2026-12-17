#import "GlintMediaObserver.h"
#import "GlintStateManager.h"
#import "GlintPrefs.h"
#import <dlfcn.h>
#import <CoreFoundation/CoreFoundation.h>
#import <os/log.h>
#import "CocxaceLog.h"

@interface SBMediaController : NSObject
+ (instancetype)sharedInstance;
- (NSString *)nowPlayingTitle;
- (NSString *)nowPlayingArtist;
- (id)nowPlayingApplication;
- (id)nowPlayingArtwork;
- (BOOL)isPlaying;
@end

// MediaRemote is looked up at runtime: iOS 10.3.3 and iOS 12 ship different
// symbol sets, so no load-time dependency on the framework is allowed.
typedef void (*MRRegisterFn)(dispatch_queue_t);
typedef void (*MRGetInfoFn)(dispatch_queue_t, void (^)(CFDictionaryRef));

static MRRegisterFn gMRRegister = NULL;
static MRGetInfoFn gMRGetInfo = NULL;
static NSDictionary *gGlintLastMRInfo = nil;

static void LoadMediaRemoteSymbols(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gMRRegister = (MRRegisterFn)dlsym(RTLD_DEFAULT, "MRMediaRemoteRegisterForNowPlayingNotifications");
        gMRGetInfo = (MRGetInfoFn)dlsym(RTLD_DEFAULT, "MRMediaRemoteGetNowPlayingInfo");
    });
}

static void _glintMediaCallback(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[GlintStateManager sharedManager] updateMusicState];
    });
}

static void _glintMediaDarwinCallback(CFNotificationCenterRef center, void *observer,
                                      CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    _glintMediaCallback();
}

@implementation GlintMediaObserver

+ (void)install {
    if (![GlintPrefs boolForKey:@"glintShowMusic" defaultValue:YES]) return;
    @try {
        LoadMediaRemoteSymbols();
        if (gMRRegister) gMRRegister(dispatch_get_main_queue());
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                        NULL,
                                        _glintMediaDarwinCallback,
                                        CFSTR("com.apple.mobilemedia.remote.nowplaying.info"),
                                        NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        [[GlintStateManager sharedManager] updateMusicState];
    } @catch (NSException *e) {
        CocxaceLog(@"Glint", @"error", @"nslog", @"[GlintMedia] install error (continuing without MediaRemote): %@", e);
    }
}

+ (void)uninstall {
    CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                       NULL,
                                       CFSTR("com.apple.mobilemedia.remote.nowplaying.info"),
                                       NULL);
    gGlintLastMRInfo = nil;
}

+ (NSDictionary *)currentNowPlayingInfo {
    @try {
        // Primary source: SBMediaController (works for Music and Safari audio).
        Class sbMediaCls = NSClassFromString(@"SBMediaController");
        if (sbMediaCls) {
            id media = [sbMediaCls performSelector:@selector(sharedInstance)];
            if (media) {
                NSString *title = nil;
                NSString *artist = nil;
                if ([media respondsToSelector:@selector(nowPlayingTitle)]) {
                    title = [media performSelector:@selector(nowPlayingTitle)];
                }
                if ([media respondsToSelector:@selector(nowPlayingArtist)]) {
                    artist = [media performSelector:@selector(nowPlayingArtist)];
                }
                if (title && title.length > 0) {
                    NSString *bundleID = @"";
                    id app = nil;
                    if ([media respondsToSelector:@selector(nowPlayingApplication)]) {
                        app = [media performSelector:@selector(nowPlayingApplication)];
                        if (app && [app respondsToSelector:@selector(bundleIdentifier)]) {
                            bundleID = [app performSelector:@selector(bundleIdentifier)];
                        }
                    }
                    UIImage *artwork = nil;
                    if ([media respondsToSelector:@selector(nowPlayingArtwork)]) {
                        id art = [media performSelector:@selector(nowPlayingArtwork)];
                        if ([art isKindOfClass:[UIImage class]]) artwork = art;
                    }
                    BOOL playing = NO;
                    if ([media respondsToSelector:@selector(isPlaying)]) playing = [media isPlaying];
                    return @{
                        @"title": title,
                        @"artist": artist ?: @"",
                        @"bundleID": bundleID ?: @"",
                        @"artwork": artwork ?: [NSNull null],
                        @"playing": @(playing),
                        @"source": @"SBMediaController"
                    };
                }
            }
        }

        // Fallback: MediaRemote via dlsym (string keys only — no extern constants).
        LoadMediaRemoteSymbols();
        if (!gMRGetInfo) return nil;
        gMRGetInfo(dispatch_get_main_queue(), ^(CFDictionaryRef info) {
            if (info) gGlintLastMRInfo = [(__bridge NSDictionary *)info copy];
            _glintMediaCallback();
        });
        NSDictionary *dict = gGlintLastMRInfo;
        if (!dict) return nil;

        NSString *title = dict[@"title"];
        NSString *artist = dict[@"artist"];
        if (!title || title.length == 0) return nil;
        UIImage *artwork = nil;
        NSData *artData = dict[@"artworkData"];
        if ([artData isKindOfClass:[NSData class]] && artData.length > 0) {
            UIImage *decoded = [UIImage imageWithData:artData];
            if (decoded) artwork = decoded;
        }
        return @{
            @"title": title,
            @"artist": artist ?: @"",
            @"bundleID": @"",
            @"artwork": artwork ?: [NSNull null],
            @"playing": @(YES),
            @"source": @"MediaRemote"
        };
    } @catch (NSException *e) {
        CocxaceLog(@"Glint", @"error", @"nslog", @"[GlintMedia] error: %@", e);
        return nil;
    }
}

@end
