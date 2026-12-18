// Chrome95 — Multi-Tab Legacy Browser for iOS 10.0-12.5 with Modern HTTPS TLS Fix & Google Omnibox
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

@interface Chrome95VC : UIViewController <WKNavigationDelegate, WKUIDelegate, UITextFieldDelegate> @end
@implementation Chrome95VC {
    UITextField *_omni;
    UIProgressView *_prog;
    NSMutableArray<WKWebView *> *_tabs;
    NSInteger _curTab;
    UIButton *_tabBtn;
    UIButton *_uaBtn;
    BOOL _desktopUA;
    UIView *_webHost;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.94 green:0.98 blue:0.96 alpha:1.0];
    _tabs = [NSMutableArray array];
    _curTab = -1;
    _desktopUA = NO;

    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    UIView *top = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 64)];
    top.backgroundColor = [UIColor colorWithRed:0.14 green:0.56 blue:0.36 alpha:1.0];
    [self.view addSubview:top];

    _omni = [[UITextField alloc] initWithFrame:CGRectMake(8, 24, W - 96, 32)];
    _omni.backgroundColor = [UIColor whiteColor];
    _omni.layer.cornerRadius = 16;
    _omni.font = [UIFont systemFontOfSize:13];
    _omni.placeholder = @" Поиск Google или URL...";
    _omni.keyboardType = UIKeyboardTypeWebSearch;
    _omni.returnKeyType = UIReturnKeyGo;
    _omni.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _omni.autocorrectionType = UITextAutocorrectionTypeNo;
    _omni.clearButtonMode = UITextFieldViewModeWhileEditing;
    _omni.delegate = self;
    _omni.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 32)];
    _omni.leftViewMode = UITextFieldViewModeAlways;
    [top addSubview:_omni];

    _tabBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _tabBtn.frame = CGRectMake(W - 82, 25, 34, 30);
    _tabBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
    _tabBtn.layer.cornerRadius = 8;
    _tabBtn.layer.borderWidth = 1.2;
    _tabBtn.layer.borderColor = [UIColor whiteColor].CGColor;
    [_tabBtn setTitle:@"1" forState:UIControlStateNormal];
    [_tabBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _tabBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [_tabBtn addTarget:self action:@selector(showTabsSheet) forControlEvents:UIControlEventTouchUpInside];
    [top addSubview:_tabBtn];

    UIButton *bmBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    bmBtn.frame = CGRectMake(W - 42, 25, 34, 30);
    bmBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
    bmBtn.layer.cornerRadius = 8;
    [bmBtn setTitle:@"★" forState:UIControlStateNormal];
    [bmBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    bmBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [bmBtn addTarget:self action:@selector(showBookmarks) forControlEvents:UIControlEventTouchUpInside];
    [top addSubview:bmBtn];

    _prog = [[UIProgressView alloc] initWithFrame:CGRectMake(0, 64, W, 2)];
    _prog.tintColor = [UIColor colorWithRed:0.12 green:0.78 blue:0.42 alpha:1.0];
    [self.view addSubview:_prog];

    _webHost = [[UIView alloc] initWithFrame:CGRectMake(0, 66, W, H - 108)];
    [self.view addSubview:_webHost];

    UIView *bot = [[UIView alloc] initWithFrame:CGRectMake(0, H - 42, W, 42)];
    bot.backgroundColor = [UIColor colorWithRed:0.96 green:0.99 blue:0.97 alpha:1.0];
    bot.layer.borderWidth = 0.8;
    bot.layer.borderColor = [UIColor colorWithRed:0.72 green:0.88 blue:0.78 alpha:1.0].CGColor;
    [self.view addSubview:bot];

    NSArray<NSString *> *icons = @[ @"◀", @"▶", @"↻", @"🏠", @"📱" ];
    SEL sels[] = { @selector(goBack), @selector(goFwd), @selector(goReload), @selector(goHome), @selector(toggleUA) };
    CGFloat bw = W / 5.0;
    for (int i = 0; i < 5; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(i * bw, 2, bw, 38);
        [b setTitle:icons[i] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor colorWithRed:0.08 green:0.42 blue:0.24 alpha:1.0] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:17];
        [b addTarget:self action:sels[i] forControlEvents:UIControlEventTouchUpInside];
        [bot addSubview:b];
        if (i == 4) _uaBtn = b;
    }

    [self openNewTabURL:@"https://www.google.com/"];
}

- (WKWebView *)activeWeb {
    if (_curTab >= 0 && _curTab < (NSInteger)_tabs.count) return _tabs[(NSUInteger)_curTab];
    return nil;
}

- (void)openNewTabURL:(NSString *)urlStr {
    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    cfg.allowsInlineMediaPlayback = YES;
    WKWebView *wv = [[WKWebView alloc] initWithFrame:_webHost.bounds configuration:cfg];
    wv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    wv.navigationDelegate = self;
    wv.UIDelegate = self;
    [_tabs addObject:wv];
    [_webHost addSubview:wv];
    [self switchToTab:(NSInteger)_tabs.count - 1];
    [self loadString:urlStr inWeb:wv];
}

- (void)switchToTab:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)_tabs.count) return;
    _curTab = idx;
    for (NSInteger i = 0; i < (NSInteger)_tabs.count; i++) {
        _tabs[(NSUInteger)i].hidden = (i != _curTab);
    }
    [_tabBtn setTitle:[NSString stringWithFormat:@"%lu", (unsigned long)_tabs.count] forState:UIControlStateNormal];
    _omni.text = [self activeWeb].URL.absoluteString ?: @"";
}

- (void)loadString:(NSString *)raw inWeb:(WKWebView *)wv {
    NSString *s = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!s.length) return;
    NSURL *u = nil;
    if ([s hasPrefix:@"http://"] || [s hasPrefix:@"https://"]) {
        u = [NSURL URLWithString:s];
    } else if ([s rangeOfString:@"."].location != NSNotFound && [s rangeOfString:@" "].location == NSNotFound) {
        u = [NSURL URLWithString:[@"https://" stringByAppendingString:s]];
    } else {
        NSString *enc = [s stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
        u = [NSURL URLWithString:[NSString stringWithFormat:@"https://www.google.com/search?q=%@", enc]];
    }
    if (!u) return;
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    NSString *ua = _desktopUA
        ? @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
        : @"Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/120.0.0.0 Mobile/15E148 Safari/604.1";
    [req setValue:ua forHTTPHeaderField:@"User-Agent"];
    [wv loadRequest:req];
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf {
    [tf resignFirstResponder];
    [self loadString:tf.text inWeb:[self activeWeb]];
    return YES;
}

- (void)goBack { if ([[self activeWeb] canGoBack]) [[self activeWeb] goBack]; }
- (void)goFwd { if ([[self activeWeb] canGoForward]) [[self activeWeb] goForward]; }
- (void)goReload { [[self activeWeb] reload]; }
- (void)goHome { [self loadString:@"https://www.google.com/" inWeb:[self activeWeb]]; }
- (void)toggleUA {
    _desktopUA = !_desktopUA;
    [_uaBtn setTitle:(_desktopUA ? @"🖥" : @"📱") forState:UIControlStateNormal];
    if ([self activeWeb].URL) [self loadString:[self activeWeb].URL.absoluteString inWeb:[self activeWeb]];
}

- (void)showTabsSheet {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Вкладки Chrome '95" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i = 0; i < (NSInteger)_tabs.count; i++) {
        WKWebView *w = _tabs[(NSUInteger)i];
        NSString *t = w.title.length ? w.title : (w.URL.host ?: @"Новая вкладка");
        NSString *lbl = [NSString stringWithFormat:@"%@%ld. %@", (i == _curTab ? @"● " : @""), (long)(i + 1), t];
        [ac addAction:[UIAlertAction actionWithTitle:lbl style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self switchToTab:i];
        }]];
    }
    if (_tabs.count < 8) {
        [ac addAction:[UIAlertAction actionWithTitle:@"＋ Новая вкладка (Google)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self openNewTabURL:@"https://www.google.com/"];
        }]];
    }
    if (_tabs.count > 1) {
        [ac addAction:[UIAlertAction actionWithTitle:@"✕ Закрыть текущую" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            WKWebView *cur = [self activeWeb];
            [cur removeFromSuperview];
            [self->_tabs removeObjectAtIndex:(NSUInteger)self->_curTab];
            [self switchToTab:MAX(0, self->_curTab - 1)];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)showBookmarks {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Быстрые сайты" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSArray<NSString *> *> *bms = @[
        @[ @"Google Поиск", @"https://www.google.com/" ],
        @[ @"DeepSeek Chat", @"https://chat.deepseek.com/" ],
        @[ @"Google Gemini", @"https://gemini.google.com/" ],
        @[ @"YouTube Mobile", @"https://m.youtube.com/" ],
        @[ @"Википедия", @"https://ru.m.wikipedia.org/" ],
        @[ @"VK Mobile", @"https://m.vk.com/" ],
        @[ @"GitHub", @"https://github.com/" ],
        @[ @"Perplexity AI", @"https://www.perplexity.ai/" ]
    ];
    for (NSArray<NSString *> *b in bms) {
        [ac addAction:[UIAlertAction actionWithTitle:b[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self loadString:b[1] inWeb:[self activeWeb]];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)webView:(WKWebView *)w didStartProvisionalNavigation:(WKNavigation *)n {
    if (w == [self activeWeb]) _prog.progress = 0.25f;
}
- (void)webView:(WKWebView *)w didFinishNavigation:(WKNavigation *)n {
    if (w == [self activeWeb]) {
        _prog.progress = 1.0f;
        _omni.text = w.URL.absoluteString ?: @"";
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            self->_prog.progress = 0.0f;
        });
    }
}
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
    self.window.rootViewController = [Chrome95VC new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class])); } }
