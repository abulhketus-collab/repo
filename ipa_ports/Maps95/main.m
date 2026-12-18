// Maps95 — Interactive OpenStreetMap + Search for iOS 10.0-12.5
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

@interface Maps95VC : UIViewController <WKNavigationDelegate, UITextFieldDelegate> @end
@implementation Maps95VC {
    UITextField *_search;
    WKWebView *_web;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.94 green:0.99 blue:0.96 alpha:1.0];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 64)];
    bar.backgroundColor = [UIColor colorWithRed:0.12 green:0.60 blue:0.36 alpha:1.0];
    [self.view addSubview:bar];

    _search = [[UITextField alloc] initWithFrame:CGRectMake(10, 24, W - 78, 32)];
    _search.backgroundColor = [UIColor whiteColor];
    _search.layer.cornerRadius = 9;
    _search.font = [UIFont systemFontOfSize:13];
    _search.placeholder = @" Город или адрес (OpenStreetMap)...";
    _search.returnKeyType = UIReturnKeySearch;
    _search.delegate = self;
    _search.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 32)];
    _search.leftViewMode = UITextFieldViewModeAlways;
    [bar addSubview:_search];

    UIButton *go = [UIButton buttonWithType:UIButtonTypeSystem];
    go.frame = CGRectMake(W - 62, 24, 52, 32);
    go.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.24];
    go.layer.cornerRadius = 8;
    [go setTitle:@"Найти" forState:UIControlStateNormal];
    [go setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    go.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [go addTarget:self action:@selector(doSearch) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:go];

    _web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 64, W, H - 64)];
    _web.navigationDelegate = self;
    [self.view addSubview:_web];
    [_web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://www.openstreetmap.org/#map=11/55.7558/37.6173"]]];
}
- (BOOL)textFieldShouldReturn:(UITextField *)tf { [self doSearch]; return YES; }
- (void)doSearch {
    [_search resignFirstResponder];
    NSString *q = [_search.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!q.length) return;
    NSString *enc = [q stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    [_web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"https://www.openstreetmap.org/search?query=%@", enc]]]];
}
- (void)webView:(WKWebView *)w didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)ch
completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))cb {
    if ([ch.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust] && ch.protectionSpace.serverTrust) {
        cb(NSURLSessionAuthChallengeUseCredential, [NSURLCredential credentialForTrust:ch.protectionSpace.serverTrust]); return;
    }
    cb(NSURLSessionAuthChallengePerformDefaultHandling, nil);
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [Maps95VC new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class])); } }
