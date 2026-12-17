#import <UIKit/UIKit.h>
#import <dlfcn.h>

@interface CocxaceSettingsAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation CocxaceSettingsAppDelegate

- (UIViewController *)fallbackControllerWithMessage:(NSString *)message {
    UIViewController *root = [[UIViewController alloc] init];
    root.title = @"ActionButton12";
    root.view.backgroundColor = [UIColor whiteColor];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(24, 120, 280, 140)];
    label.text = message;
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = [UIColor darkGrayColor];
    [root.view addSubview:label];
    return root;
}

- (UIViewController *)settingsController {
    UIViewController *root = nil;
    @try {
        // PSListController and friends live in Preferences.
        dlopen("/System/Library/PrivateFrameworks/Preferences.framework/Preferences", RTLD_NOW);
        NSBundle *prefBundle = [NSBundle bundleWithPath:@"/Library/PreferenceBundles/ActionButton12Prefs.bundle"];
        if ([prefBundle load]) {
            Class cls = [prefBundle principalClass];
            if (!cls) cls = NSClassFromString(@"AB12RootListController");
            if (cls) {
                root = [[cls alloc] init];
                if ([root respondsToSelector:@selector(setBundle:)]) {
                    [root performSelector:@selector(setBundle:) withObject:prefBundle];
                }
                root.title = @"ActionButton12";
            }
        }
    } @catch (NSException *e) {
        root = nil;
    }
    if (!root) {
        root = [self fallbackControllerWithMessage:@"The ActionButton12 settings could not be loaded. Make sure the tweak is installed and respring."];
    }
    return root;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    UIViewController *root = [self settingsController];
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
