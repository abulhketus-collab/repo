#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "AB12Common.h"
#import "AB12Manager.h"
#import "AB12Prefs.h"
#import <os/log.h>
#import "CocxaceLog.h"

static BOOL AB12IsDeviceLocked(void) {
    @try {
        Class lsmCls = NSClassFromString(@"SBLockScreenManager");
        if (!lsmCls || ![lsmCls respondsToSelector:@selector(sharedInstance)]) return NO;
        id lsm = ((id (*)(id, SEL))objc_msgSend)(lsmCls, @selector(sharedInstance));
        if (!lsm) return NO;
        if ([lsm respondsToSelector:@selector(isUILocked)] &&
            ((BOOL (*)(id, SEL))objc_msgSend)(lsm, @selector(isUILocked))) return YES;
        if ([lsm respondsToSelector:@selector(isPasscodeLockVisible)] &&
            ((BOOL (*)(id, SEL))objc_msgSend)(lsm, @selector(isPasscodeLockVisible))) return YES;
    } @catch (NSException *e) {}
    return NO;
}

static BOOL AB12ShouldHandlePowerTrigger(void) {
    if ([AB12Prefs boolForKey:@"safetyDisabled" defaultValue:NO]) return NO;
    if (AB12IsDeviceLocked()) return NO;
    AB12Manager *mgr = [AB12Manager sharedManager];
    return mgr.enabled && (mgr.trigger == AB12TriggerPower || mgr.trigger == AB12TriggerBoth);
}

static BOOL AB12ShouldHandleHomeTrigger(void) {
    if ([AB12Prefs boolForKey:@"safetyDisabled" defaultValue:NO]) return NO;
    if (AB12IsDeviceLocked()) return NO;
    AB12Manager *mgr = [AB12Manager sharedManager];
    return mgr.enabled && (mgr.trigger == AB12TriggerHome || mgr.trigger == AB12TriggerBoth);
}

%group ActionButton12Group

// Real iOS 10-12 Power / Lock button long-press handlers.
// Safety rule: if the HUD is ALREADY visible, hide it and pass through %orig
// so the user can ALWAYS reach native Slide to Power Off!
%hook SBLockHardwareButtonActions

- (void)performLongPressActions {
    if (AB12ShouldHandlePowerTrigger()) {
        AB12Manager *mgr = [AB12Manager sharedManager];
        if ([mgr isHUDVisible]) {
            [mgr hideHUD];
            %orig;
            return;
        }
        [mgr toggleHUD];
        return;
    }
    %orig;
}

%end

%hook SBLockHardwareButton

- (void)longPress:(id)recognizer {
    if (AB12ShouldHandlePowerTrigger()) {
        BOOL isBegan = YES;
        if ([recognizer isKindOfClass:[UIGestureRecognizer class]]) {
            isBegan = ([(UIGestureRecognizer *)recognizer state] == UIGestureRecognizerStateBegan);
        }
        if (isBegan) {
            AB12Manager *mgr = [AB12Manager sharedManager];
            if ([mgr isHUDVisible]) {
                [mgr hideHUD];
                %orig;
                return;
            }
            [mgr toggleHUD];
            return;
        }
        return;
    }
    %orig;
}

%end

// Real iOS 10-12 Home button double-press handlers (only when Home/Both selected).
%hook SBHomeHardwareButtonActions

- (void)performDoublePressDownActions {
    if (AB12ShouldHandleHomeTrigger()) {
        [[AB12Manager sharedManager] toggleHUD];
        return;
    }
    %orig;
}

%end

%hook SBHomeHardwareButton

- (void)doublePressUp:(id)recognizer {
    if (AB12ShouldHandleHomeTrigger()) {
        BOOL isEnded = YES;
        if ([recognizer isKindOfClass:[UIGestureRecognizer class]]) {
            isEnded = ([(UIGestureRecognizer *)recognizer state] == UIGestureRecognizerStateEnded);
        }
        if (isEnded) {
            [[AB12Manager sharedManager] toggleHUD];
            return;
        }
        return;
    }
    %orig;
}

%end

%end  // %group ActionButton12Group

%ctor {
    CocxaceLog(@"ActionButton12", @"info", @"launch", @"process=%@", [[NSProcessInfo processInfo] processName]);
    @autoreleasepool {
        [AB12Prefs sharedPrefs];
        %init(ActionButton12Group);
    }
}

__attribute__((destructor)) static void cleanupActionButton12(void) {
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                [[AB12Manager sharedManager] destroy];
            } @catch (NSException *e) {}
        });
    }
}
