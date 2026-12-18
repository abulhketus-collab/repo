#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import "CocxaceSettingsController.h"

@interface CocxaceSettingsAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation CocxaceSettingsAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    self.window.backgroundColor = [UIColor whiteColor];
    NSDictionary *defaults = @{
            @"enabled": @YES,
            @"disableTorch": @NO,
            @"disableCamera": @NO,
            @"disableVoiceMemos": @NO,
            @"disableScreenshot": @NO,
            @"showSliders": @YES,
            @"trigger": @(0),
            @"action1": @(0),
            @"action2": @(1),
            @"action3": @(2),
            @"action4": @(3),
            @"haptics": @YES,
            @"auraDebug": @NO,
            @"preset": @(-1),
            @"resetDefaults": @NO,
            @"safetyDisabled": @NO
        };
    CocxacePresetHandler presetHandler = ^(NSInteger preset, NSString *domain) {
            if (preset == 0) {
                NSDictionary *m = @{@"disableTorch":@NO,@"disableCamera":@NO,@"disableVoiceMemos":@NO,@"disableScreenshot":@NO,@"showSliders":@YES,@"action1":@(0),@"action2":@(1),@"action3":@(2),@"action4":@(3)};
                for (NSString *k in m) CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)m[k], (__bridge CFStringRef)domain);
                CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
            } else if (preset == 1) {
                NSDictionary *m = @{@"disableTorch":@NO,@"disableCamera":@NO,@"disableVoiceMemos":@YES,@"disableScreenshot":@YES,@"showSliders":@NO,@"action1":@(0),@"action2":@(1),@"action3":@(0),@"action4":@(1)};
                for (NSString *k in m) CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)m[k], (__bridge CFStringRef)domain);
                CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
            }
        };
    CocxaceSettingsController *root = [[CocxaceSettingsController alloc] initWithTitle:@"Aura"
                                                                                domain:@"com.cocxace.aura"
                                                                            bundlePath:@"/Library/PreferenceBundles/Auraprefs.bundle"
                                                                    reloadNotification:@"com.cocxace.aura/reload"
                                                                                 modal:NO
                                                                         resetDefaults:defaults
                                                                         presetHandler:presetHandler];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:root];
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, @"CocxaceSettingsAppDelegate");
    }
}
