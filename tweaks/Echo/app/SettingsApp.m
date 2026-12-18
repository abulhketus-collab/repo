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
            @"carrierText": @"cocxace \u26A1",
            @"resetDefaults": @NO,
            @"safetyDisabled": @NO
        };
    CocxacePresetHandler presetHandler = nil;
    CocxaceSettingsController *root = [[CocxaceSettingsController alloc] initWithTitle:@"Echo"
                                                                                domain:@"com.cocxace.echo"
                                                                            bundlePath:@"/Library/PreferenceBundles/Echoprefs.bundle"
                                                                    reloadNotification:@"com.cocxace.echo/reload"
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
