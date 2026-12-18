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
            @"opacity": @(0.90),
            @"opacityChoice": @(3),
            @"showDate": @YES,
            @"preset": @(-1),
            @"resetDefaults": @NO,
            @"luminaDebug": @NO,
            @"safetyDisabled": @NO
        };
    CocxacePresetHandler presetHandler = ^(NSInteger preset, NSString *domain) {
            if (preset == 0) {
                CFPreferencesSetAppValue(CFSTR("opacity"), (__bridge CFPropertyListRef)@(0.90), (__bridge CFStringRef)domain);
                CFPreferencesSetAppValue(CFSTR("opacityChoice"), (__bridge CFPropertyListRef)@(3), (__bridge CFStringRef)domain);
                CFPreferencesSetAppValue(CFSTR("showDate"), kCFBooleanTrue, (__bridge CFStringRef)domain);
                CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
            } else if (preset == 1) {
                CFPreferencesSetAppValue(CFSTR("opacity"), (__bridge CFPropertyListRef)@(0.97), (__bridge CFStringRef)domain);
                CFPreferencesSetAppValue(CFSTR("opacityChoice"), (__bridge CFPropertyListRef)@(3), (__bridge CFStringRef)domain);
                CFPreferencesSetAppValue(CFSTR("showDate"), kCFBooleanFalse, (__bridge CFStringRef)domain);
                CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
            }
        };
    CocxaceSettingsController *root = [[CocxaceSettingsController alloc] initWithTitle:@"Lumina"
                                                                                domain:@"com.cocxace.lumina"
                                                                            bundlePath:@"/Library/PreferenceBundles/Luminaprefs.bundle"
                                                                    reloadNotification:@"com.cocxace.lumina/reload"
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
