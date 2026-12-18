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
            @"highThreshold": @(40.0),
            @"lowThreshold": @(20.0),
            @"highColorChoice": @(0),
            @"midColorChoice": @(1),
            @"lowColorChoice": @(2),
            @"preset": @(-1),
            @"resetDefaults": @NO,
            @"voltDebug": @NO,
            @"safetyDisabled": @NO
        };
    CocxacePresetHandler presetHandler = ^(NSInteger preset, NSString *domain) {
            if (preset == 0) {
                NSDictionary *m = @{@"highThreshold":@(40),@"lowThreshold":@(20),@"highColorChoice":@(0),@"midColorChoice":@(1),@"lowColorChoice":@(2)};
                for (NSString *k in m) CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)m[k], (__bridge CFStringRef)domain);
                CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
            } else if (preset == 1) {
                NSDictionary *m = @{@"highThreshold":@(40),@"lowThreshold":@(20),@"highColorChoice":@(8),@"midColorChoice":@(6),@"lowColorChoice":@(2)};
                for (NSString *k in m) CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)m[k], (__bridge CFStringRef)domain);
                CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
            }
        };
    CocxaceSettingsController *root = [[CocxaceSettingsController alloc] initWithTitle:@"Volt"
                                                                                domain:@"com.cocxace.volt"
                                                                            bundlePath:@"/Library/PreferenceBundles/Voltprefs.bundle"
                                                                    reloadNotification:@"com.cocxace.volt/reload"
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
