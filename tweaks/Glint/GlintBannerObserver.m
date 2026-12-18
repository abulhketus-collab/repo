#import "GlintBannerObserver.h"
#import "GlintStateManager.h"
#import "GlintPrefs.h"
#import <os/log.h>
#import <objc/runtime.h>
#import <string.h>
#import "CocxaceLog.h"

// GlintBannerObserver v1.2.10
//
// iOS 10 and iOS 12 use completely different banner plumbing:
//
//  * iOS 12.4 SBBulletinBannerController:
//      _presentBulletin: / _presentBulletin:animated:
//      _presentBannerView: / _presentBannerView:animated:
//      _dismissBannerView: / _dismissBulletin: / dismissBanner:
//
//  * iOS 10 SBBulletinBannerController is a SBUIBannerSource. The banner
//    controller pulls the next item through dequeueNextBannerItemForTarget:,
//    which returns an SBBulletinBannerItem (seedBulletin/title/message/...).
//    Dismissal goes through SBBannerController:
//      _tryToDismissWithAnimation:reason:forceEvenIfBusy:completion:
//      dismissBannerWithAnimation:reason:forceEvenIfBusy:completion:
//      dismissBannerWithAnimation:reason:forceEvenIfBusy:
//      dismissBannerWithAnimation:reason:
//      dismissCurrentBannerContextForSource:
//
// Every selector gets its own hook function with the matching arity and its
// own original IMP pointer. Earlier builds called a 2-argument hook for the
// 3-argument animated: selectors and restored the wrong selector on uninstall.

typedef struct {
    __unsafe_unretained Class cls;
    const char *selName;
    IMP orig;
} GlintBannerHook;

static GlintBannerHook gHooks[24];
static int gHookCount = 0;
static BOOL gInstalled = NO;

// Present hooks: SBBulletinBannerController
static IMP gOrig_presentBulletin = NULL;
static IMP gOrig_presentBulletinAnimated = NULL;
static IMP gOrig_presentBannerView = NULL;
static IMP gOrig_presentBannerViewAnimated = NULL;
static IMP gOrig_dismissBannerView = NULL;
static IMP gOrig_dismissBulletin = NULL;
static IMP gOrig_dismissBanner = NULL;

// iOS 10: SBBulletinBannerController (banner source)
static IMP gOrig_dequeueNext = NULL;

// iOS 10: SBBannerController (banner presenter)
static IMP gOrig_bcTryDismiss5 = NULL;
static IMP gOrig_bcDismiss5 = NULL;
static IMP gOrig_bcDismiss4 = NULL;
static IMP gOrig_bcDismiss3 = NULL;
static IMP gOrig_bcDismissContext = NULL;

static id GlintSafeValue(id obj, NSString *key) {
    if (!obj) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (NSException *e) {
        return nil;
    }
}

// Pull the bulletin out of a banner view / context / item when the hooked
// method only hands us a wrapper object.
static id GlintExtractBulletin(id obj) {
    if (!obj) return nil;
    if ([obj isKindOfClass:[NSDictionary class]]) return obj;
    NSArray *keys = @[@"bulletin", @"_bulletin", @"bannerItem", @"_bannerItem", @"item", @"seedBulletin", @"context", @"_context"];
    for (NSString *key in keys) {
        id v = GlintSafeValue(obj, key);
        if (v && v != obj) return v;
    }
    return obj;
}

static BOOL GlintAddHook(Class cls, const char *selName, IMP replacement, IMP *outOrig) {
    if (!cls || !selName || !replacement) return NO;
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return NO;
    for (int i = 0; i < gHookCount; i++) {
        if (gHooks[i].cls == cls && strcmp(gHooks[i].selName, selName) == 0) return NO;
    }
    if (gHookCount >= (int)(sizeof(gHooks) / sizeof(gHooks[0]))) return NO;
    IMP orig = method_setImplementation(m, replacement);
    gHooks[gHookCount].cls = cls;
    gHooks[gHookCount].selName = selName;
    gHooks[gHookCount].orig = orig;
    gHookCount++;
    if (outOrig) *outOrig = orig;
    os_log(OS_LOG_DEFAULT, "[GlintBanner] hooked %s", selName);
    return YES;
}

static void GlintNoteBulletin(id bulletin) {
    if (!bulletin) return;
    if (![GlintPrefs boolForKey:@"glintShowNotifications" defaultValue:YES]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            [[GlintStateManager sharedManager] addNotificationBulletin:bulletin];
        } @catch (NSException *e) {
            CocxaceLog(@"Glint", @"error", @"banner_add", @"%@", e);
        }
    });
}

static void GlintNoteDismissal(id object) {
    id bulletin = object ? GlintExtractBulletin(object) : nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            [[GlintStateManager sharedManager] removeNotificationForBulletin:bulletin];
        } @catch (NSException *e) {
            CocxaceLog(@"Glint", @"error", @"banner_remove", @"%@", e);
        }
    });
}

// Current item of the iOS 10 SBBannerController, read before the original
// dismissal implementation clears its ivars.
static id GlintCurrentBannerItem(id controller) {
    id item = GlintSafeValue(controller, @"_bannerItem");
    if (!item) item = GlintSafeValue(controller, @"bannerItem");
    if (!item) {
        id ctx = GlintSafeValue(controller, @"_bannerContext");
        if (ctx) item = GlintExtractBulletin(ctx);
    }
    return item;
}

#pragma mark - Present hooks (2-argument selectors)

static void hook_presentBulletin(id self, SEL _cmd, id bulletin) {
    if (gOrig_presentBulletin) ((void (*)(id, SEL, id))gOrig_presentBulletin)(self, _cmd, bulletin);
    GlintNoteBulletin(GlintExtractBulletin(bulletin));
}

static void hook_presentBannerView(id self, SEL _cmd, id bannerView) {
    if (gOrig_presentBannerView) ((void (*)(id, SEL, id))gOrig_presentBannerView)(self, _cmd, bannerView);
    GlintNoteBulletin(GlintExtractBulletin(bannerView));
}

#pragma mark - Present hooks (3-argument animated: selectors)

static void hook_presentBulletinAnimated(id self, SEL _cmd, id bulletin, BOOL animated) {
    if (gOrig_presentBulletinAnimated) ((void (*)(id, SEL, id, BOOL))gOrig_presentBulletinAnimated)(self, _cmd, bulletin, animated);
    GlintNoteBulletin(GlintExtractBulletin(bulletin));
}

static void hook_presentBannerViewAnimated(id self, SEL _cmd, id bannerView, BOOL animated) {
    if (gOrig_presentBannerViewAnimated) ((void (*)(id, SEL, id, BOOL))gOrig_presentBannerViewAnimated)(self, _cmd, bannerView, animated);
    GlintNoteBulletin(GlintExtractBulletin(bannerView));
}

#pragma mark - Dismiss hooks on SBBulletinBannerController

static void hook_dismissBannerView(id self, SEL _cmd, id bannerView) {
    if (gOrig_dismissBannerView) ((void (*)(id, SEL, id))gOrig_dismissBannerView)(self, _cmd, bannerView);
    GlintNoteDismissal(bannerView);
}

static void hook_dismissBulletin(id self, SEL _cmd, id bulletin) {
    if (gOrig_dismissBulletin) ((void (*)(id, SEL, id))gOrig_dismissBulletin)(self, _cmd, bulletin);
    GlintNoteDismissal(bulletin);
}

static void hook_dismissBanner(id self, SEL _cmd, id banner) {
    if (gOrig_dismissBanner) ((void (*)(id, SEL, id))gOrig_dismissBanner)(self, _cmd, banner);
    GlintNoteDismissal(banner);
}

#pragma mark - iOS 10 banner source hook

static id hook_dequeueNextBannerItem(id self, SEL _cmd, id target) {
    id item = nil;
    if (gOrig_dequeueNext) item = ((id (*)(id, SEL, id))gOrig_dequeueNext)(self, _cmd, target);
    if (item) GlintNoteBulletin(GlintExtractBulletin(item));
    return item;
}

#pragma mark - iOS 10 SBBannerController dismissal hooks

static void hook_bcTryDismiss5(id self, SEL _cmd, BOOL animated, long long reason, BOOL force, id completion) {
    id item = GlintCurrentBannerItem(self);
    if (gOrig_bcTryDismiss5) ((void (*)(id, SEL, BOOL, long long, BOOL, id))gOrig_bcTryDismiss5)(self, _cmd, animated, reason, force, completion);
    GlintNoteDismissal(item);
}

static void hook_bcDismiss5(id self, SEL _cmd, BOOL animated, long long reason, BOOL force, id completion) {
    id item = GlintCurrentBannerItem(self);
    if (gOrig_bcDismiss5) ((void (*)(id, SEL, BOOL, long long, BOOL, id))gOrig_bcDismiss5)(self, _cmd, animated, reason, force, completion);
    GlintNoteDismissal(item);
}

static void hook_bcDismiss4(id self, SEL _cmd, BOOL animated, long long reason, BOOL force) {
    id item = GlintCurrentBannerItem(self);
    if (gOrig_bcDismiss4) ((void (*)(id, SEL, BOOL, long long, BOOL))gOrig_bcDismiss4)(self, _cmd, animated, reason, force);
    GlintNoteDismissal(item);
}

static void hook_bcDismiss3(id self, SEL _cmd, BOOL animated, long long reason) {
    id item = GlintCurrentBannerItem(self);
    if (gOrig_bcDismiss3) ((void (*)(id, SEL, BOOL, long long))gOrig_bcDismiss3)(self, _cmd, animated, reason);
    GlintNoteDismissal(item);
}

static void hook_bcDismissContext(id self, SEL _cmd, id source) {
    id item = GlintCurrentBannerItem(self);
    if (gOrig_bcDismissContext) ((void (*)(id, SEL, id))gOrig_bcDismissContext)(self, _cmd, source);
    GlintNoteDismissal(item);
}

@implementation GlintBannerObserver

+ (void)install {
    if (gInstalled) return;
    if (![GlintPrefs boolForKey:@"glintShowNotifications" defaultValue:YES]) return;

    @try {
        gHookCount = 0;

        Class bbc = NSClassFromString(@"SBBulletinBannerController");
        if (bbc) {
            // iOS 12 presentation / dismissal
            GlintAddHook(bbc, "_presentBulletin:", (IMP)hook_presentBulletin, &gOrig_presentBulletin);
            GlintAddHook(bbc, "_presentBulletin:animated:", (IMP)hook_presentBulletinAnimated, &gOrig_presentBulletinAnimated);
            GlintAddHook(bbc, "_presentBannerView:", (IMP)hook_presentBannerView, &gOrig_presentBannerView);
            GlintAddHook(bbc, "_presentBannerView:animated:", (IMP)hook_presentBannerViewAnimated, &gOrig_presentBannerViewAnimated);
            GlintAddHook(bbc, "_dismissBannerView:", (IMP)hook_dismissBannerView, &gOrig_dismissBannerView);
            GlintAddHook(bbc, "_dismissBulletin:", (IMP)hook_dismissBulletin, &gOrig_dismissBulletin);
            GlintAddHook(bbc, "dismissBanner:", (IMP)hook_dismissBanner, &gOrig_dismissBanner);
            // iOS 10: banner source hands the next item to SBBannerController
            GlintAddHook(bbc, "dequeueNextBannerItemForTarget:", (IMP)hook_dequeueNextBannerItem, &gOrig_dequeueNext);
        }

        Class bc = NSClassFromString(@"SBBannerController");
        if (bc) {
            // iOS 10 dismissal paths
            GlintAddHook(bc, "_tryToDismissWithAnimation:reason:forceEvenIfBusy:completion:", (IMP)hook_bcTryDismiss5, &gOrig_bcTryDismiss5);
            GlintAddHook(bc, "dismissBannerWithAnimation:reason:forceEvenIfBusy:completion:", (IMP)hook_bcDismiss5, &gOrig_bcDismiss5);
            GlintAddHook(bc, "dismissBannerWithAnimation:reason:forceEvenIfBusy:", (IMP)hook_bcDismiss4, &gOrig_bcDismiss4);
            GlintAddHook(bc, "dismissBannerWithAnimation:reason:", (IMP)hook_bcDismiss3, &gOrig_bcDismiss3);
            GlintAddHook(bc, "dismissCurrentBannerContextForSource:", (IMP)hook_bcDismissContext, &gOrig_bcDismissContext);
        }

        gInstalled = (gHookCount > 0);
        os_log(OS_LOG_DEFAULT, "[GlintBanner] install complete: %d hooks", gHookCount);
        CocxaceLog(@"Glint", @"info", @"banner_install", @"hooks=%d", gHookCount);
        if (gHookCount == 0) {
            NSLog(@"[GlintBanner] no banner selectors found on this firmware");
        }
    } @catch (NSException *e) {
        os_log_error(OS_LOG_DEFAULT, "[GlintBanner] install failed: %@", e);
        CocxaceLog(@"Glint", @"error", @"banner_install", @"%@", e);
    }
}

+ (void)uninstall {
    for (int i = 0; i < gHookCount; i++) {
        SEL sel = sel_registerName(gHooks[i].selName);
        Method m = gHooks[i].cls ? class_getInstanceMethod(gHooks[i].cls, sel) : NULL;
        if (m && gHooks[i].orig) {
            method_setImplementation(m, gHooks[i].orig);
        }
    }
    gHookCount = 0;
    gInstalled = NO;
    gOrig_presentBulletin = NULL;
    gOrig_presentBulletinAnimated = NULL;
    gOrig_presentBannerView = NULL;
    gOrig_presentBannerViewAnimated = NULL;
    gOrig_dismissBannerView = NULL;
    gOrig_dismissBulletin = NULL;
    gOrig_dismissBanner = NULL;
    gOrig_dequeueNext = NULL;
    gOrig_bcTryDismiss5 = NULL;
    gOrig_bcDismiss5 = NULL;
    gOrig_bcDismiss4 = NULL;
    gOrig_bcDismiss3 = NULL;
    gOrig_bcDismissContext = NULL;
}

@end
