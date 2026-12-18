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
            @"enableGlint": @YES,
            @"glintAlwaysShowPill": @YES,
            @"glintShowNotifications": @YES,
            @"glintShowCharging": @YES,
            @"glintShowMusic": @YES,
            @"glintShowArtwork": @YES,
            @"glintBeatPulse": @YES,
            @"glintShowTimer": @YES,
            @"glintShowTorch": @YES,
            @"glintGlowEnabled": @YES,
            @"glintGlowStrength": @(55.0),
            @"glintGlowRadius": @(14.0),
            @"glintGlowSpeed": @(5.0),
            @"glintGlowHue": @(190.0),
            @"glintGlowHue2": @(258.0),
            @"glintGlowRainbow": @NO,
            @"glintGlowBlink": @NO,
            @"glintPosition": @"top",
            @"glintCornerRadius": @(16.0),
            @"glintExpandedHeight": @(140.0),
            @"glintSpringStiffness": @(200.0),
            @"glintSpringDamping": @(18.0),
            @"glintAutoCollapseDelay": @(4.0),
            @"glintHapticOnTap": @YES,
            @"glintDebug": @NO,
            @"safetyDisabled": @NO
        };
    CocxacePresetHandler presetHandler = nil;
    CocxaceSettingsController *root = [[CocxaceSettingsController alloc] initWithTitle:@"Glint"
                                                                                domain:@"com.cocxace.glint"
                                                                            bundlePath:@"/Library/PreferenceBundles/GlintPreferences.bundle"
                                                                    reloadNotification:@"com.cocxace.glint/reload"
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
