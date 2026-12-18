// Google — Native Web Shell with iOS 10.3.3 TLS Fix
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

@interface WebShellVC : UIViewController <WKNavigationDelegate, WKUIDelegate> @end
@implementation WebShellVC {
    WKWebView *_web;
    NSArray<NSString *> *_urls;
    UISegmentedControl *_seg;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.95 green:0.99 blue:0.97 alpha:1.0];
    _urls = @[ @"https://www.google.com/", @"https://www.google.com/imghp", @"https://news.google.com/", @"https://translate.google.com/" ];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    UIView *hdr = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 60)];
    hdr.backgroundColor = [UIColor colorWithRed:0.17 green:0.52 blue:0.92 alpha:1.0];
    [self.view addSubview:hdr];

    UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
    back.frame = CGRectMake(8, 24, 34, 28);
    back.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
    back.layer.cornerRadius = 7;
    [back setTitle:@"◀" forState:UIControlStateNormal];
    [back setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [back addTarget:self action:@selector(goBack) forControlEvents:UIControlEventTouchUpInside];
    [hdr addSubview:back];

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(48, 22, W - 96, 32)];
    lbl.text = @"Google";
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.font = [UIFont boldSystemFontOfSize:15];
    lbl.textColor = [UIColor whiteColor];
    [hdr addSubview:lbl];

    UIButton *rel = [UIButton buttonWithType:UIButtonTypeSystem];
    rel.frame = CGRectMake(W - 42, 24, 34, 28);
    rel.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
    rel.layer.cornerRadius = 7;
    [rel setTitle:@"↻" forState:UIControlStateNormal];
    [rel setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [rel addTarget:self action:@selector(goReload) forControlEvents:UIControlEventTouchUpInside];
    [hdr addSubview:rel];

    _seg = [[UISegmentedControl alloc] initWithItems:@[ @"Поиск", @"Картинки", @"Новости", @"Перевод" ]];
    _seg.frame = CGRectMake(8, 65, W - 16, 28);
    _seg.selectedSegmentIndex = 0;
    _seg.tintColor = [UIColor colorWithRed:0.17 green:0.52 blue:0.92 alpha:1.0];
    [_seg addTarget:self action:@selector(tabChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_seg];

    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    cfg.allowsInlineMediaPlayback = YES;
    _web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 98, W, H - 98) configuration:cfg];
    _web.navigationDelegate = self;
    _web.UIDelegate = self;
    [self.view addSubview:_web];
    [self loadURL:@"https://www.google.com/"];
}
- (void)loadURL:(NSString *)u {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:u]];
    [r setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1" forHTTPHeaderField:@"User-Agent"];
    [_web loadRequest:r];
}
- (void)tabChanged { [self loadURL:_urls[(NSUInteger)_seg.selectedSegmentIndex]]; }
- (void)goBack { if ([_web canGoBack]) [_web goBack]; }
- (void)goReload { [_web reload]; }
- (WKWebView *)webView:(WKWebView *)w createWebViewWithConfiguration:(WKWebViewConfiguration *)c forNavigationAction:(WKNavigationAction *)act windowFeatures:(WKWindowFeatures *)f {
    if (act.request.URL) [w loadRequest:act.request];
    return nil;
}
- (void)webView:(WKWebView *)w didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)ch
completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))cb {
    if ([ch.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust] && ch.protectionSpace.serverTrust) {
        cb(NSURLSessionAuthChallengeUseCredential, [NSURLCredential credentialForTrust:ch.protectionSpace.serverTrust]);
        return;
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
    self.window.rootViewController = [WebShellVC new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class])); } }
