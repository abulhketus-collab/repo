// 4PDA '95 — Native 4PDA Forum, Firmwares (Android/iOS), DevDB & News Client for iOS 10.0 - 12.5.8
// Built with iOS 10.3.3 modern TLS support, instant firmware search & saved topic bookmarks.
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

static NSString * const k4PDABookmarksKey = @"fourpda95_saved_topics_v1";

static UIColor *FourPDABlue(void)     { return [UIColor colorWithRed:0.000 green:0.447 blue:0.737 alpha:1.0]; } // #0072BC
static UIColor *FourPDABlueDark(void) { return [UIColor colorWithRed:0.000 green:0.320 blue:0.550 alpha:1.0]; }
static UIColor *FourPDABg(void)       { return [UIColor colorWithRed:0.945 green:0.965 blue:0.985 alpha:1.0]; }

@interface FourPDA95VC : UIViewController <WKNavigationDelegate, WKUIDelegate, UITextFieldDelegate>
@end

@implementation FourPDA95VC {
    UIView *_header;
    UITextField *_searchField;
    UIButton *_backBtn;
    UIButton *_fwdBtn;
    UIButton *_menuBtn;
    UIButton *_reloadBtn;
    UIView *_tabBar;
    UISegmentedControl *_seg;
    UIProgressView *_prog;
    WKWebView *_web;
    UIView *_bottomBar;
    UIButton *_uaBtn;
    UILabel *_statusHost;
    NSArray<NSString *> *_tabURLs;
    BOOL _desktopMode;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = FourPDABg();
    _desktopMode = NO;

    _tabURLs = @[
        @"https://4pda.to/forum/index.php?act=idx",        // Форум
        @"https://4pda.to/forum/index.php?showforum=268",  // Android - Прошивки
        @"https://4pda.to/forum/index.php?showforum=143",  // iOS - Прошивки
        @"https://4pda.to/devdb/",                         // DevDB
        @"https://4pda.to/"                                // Новости
    ];

    _header = [[UIView alloc] init];
    _header.backgroundColor = FourPDABlue();
    [self.view addSubview:_header];

    _backBtn = [self makeHeaderBtn:@"◀" sel:@selector(goBack)];
    [_header addSubview:_backBtn];

    _searchField = [[UITextField alloc] init];
    _searchField.backgroundColor = [UIColor whiteColor];
    _searchField.layer.cornerRadius = 15.0;
    _searchField.font = [UIFont systemFontOfSize:12.5];
    _searchField.textColor = [UIColor colorWithWhite:0.10 alpha:1.0];
    _searchField.tintColor = FourPDABlue();
    _searchField.placeholder = @" 🔍 Поиск прошивок на 4PDA...";
    _searchField.returnKeyType = UIReturnKeySearch;
    _searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    _searchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _searchField.delegate = self;
    _searchField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 30)];
    _searchField.leftViewMode = UITextFieldViewModeAlways;
    [_header addSubview:_searchField];

    _menuBtn = [self makeHeaderBtn:@"★" sel:@selector(showQuickMenu)];
    [_header addSubview:_menuBtn];

    _reloadBtn = [self makeHeaderBtn:@"↻" sel:@selector(goReload)];
    [_header addSubview:_reloadBtn];

    _tabBar = [[UIView alloc] init];
    _tabBar.backgroundColor = FourPDABg();
    _tabBar.layer.borderWidth = 0.5;
    _tabBar.layer.borderColor = [UIColor colorWithRed:0.78 green:0.86 blue:0.93 alpha:1.0].CGColor;
    [self.view addSubview:_tabBar];

    _seg = [[UISegmentedControl alloc] initWithItems:@[ @"Форум", @"Android", @"iOS", @"DevDB", @"Новости" ]];
    _seg.selectedSegmentIndex = 0;
    _seg.tintColor = FourPDABlue();
    [_seg setTitleTextAttributes:@{ NSFontAttributeName : [UIFont boldSystemFontOfSize:10.5] } forState:UIControlStateNormal];
    [_seg addTarget:self action:@selector(tabChanged) forControlEvents:UIControlEventValueChanged];
    [_tabBar addSubview:_seg];

    _prog = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _prog.tintColor = [UIColor colorWithRed:0.06 green:0.74 blue:0.42 alpha:1.0];
    _prog.trackTintColor = [UIColor clearColor];
    _prog.hidden = YES;
    [self.view addSubview:_prog];

    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    cfg.allowsInlineMediaPlayback = YES;
    cfg.websiteDataStore = [WKWebsiteDataStore defaultDataStore];
    _web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:cfg];
    _web.navigationDelegate = self;
    _web.UIDelegate = self;
    _web.allowsBackForwardNavigationGestures = YES;
    [_web addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:NULL];
    [self.view addSubview:_web];

    _bottomBar = [[UIView alloc] init];
    _bottomBar.backgroundColor = FourPDABg();
    _bottomBar.layer.borderWidth = 0.7;
    _bottomBar.layer.borderColor = [UIColor colorWithRed:0.76 green:0.85 blue:0.92 alpha:1.0].CGColor;
    [self.view addSubview:_bottomBar];

    _fwdBtn = [self makeBottomBtn:@"▶" sel:@selector(goForward)];
    UIButton *loginBtn = [self makeBottomBtn:@"🔑 Вход" sel:@selector(openLogin)];
    UIButton *saveBtn  = [self makeBottomBtn:@"🔖 +Закл" sel:@selector(saveCurrentBookmark)];
    _uaBtn             = [self makeBottomBtn:@"📱 Моб" sel:@selector(toggleDesktopMode)];
    UIButton *shareBtn = [self makeBottomBtn:@"↗" sel:@selector(shareCurrentURL)];
    loginBtn.tag = 101;
    saveBtn.tag = 102;
    shareBtn.tag = 104;
    [_bottomBar addSubview:_fwdBtn];
    [_bottomBar addSubview:loginBtn];
    [_bottomBar addSubview:saveBtn];
    [_bottomBar addSubview:_uaBtn];
    [_bottomBar addSubview:shareBtn];

    [self loadURLString:_tabURLs[0]];
}

- (void)dealloc {
    @try { [_web removeObserver:self forKeyPath:@"estimatedProgress"]; } @catch (NSException *e) {}
}

- (UIButton *)makeHeaderBtn:(NSString *)title sel:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.20];
    b.layer.cornerRadius = 8.0;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIButton *)makeBottomBtn:(NSString *)title sel:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:FourPDABlueDark() forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    CGFloat top = 20.0;
    CGFloat bot = 0.0;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wpartial-availability"
    if ([self.view respondsToSelector:NSSelectorFromString(@"safeAreaInsets")]) {
        top = MAX(20.0, self.view.safeAreaInsets.top);
        bot = self.view.safeAreaInsets.bottom;
    }
#pragma clang diagnostic pop

    _header.frame = CGRectMake(0, 0, W, top + 42.0);
    CGFloat hy = top + 5.0;
    _backBtn.frame = CGRectMake(6, hy, 32, 31);
    _reloadBtn.frame = CGRectMake(W - 38, hy, 32, 31);
    _menuBtn.frame = CGRectMake(W - 75, hy, 32, 31);
    _searchField.frame = CGRectMake(43, hy, W - 123, 31);

    CGFloat ty = CGRectGetMaxY(_header.frame);
    _tabBar.frame = CGRectMake(0, ty, W, 34.0);
    _seg.frame = CGRectMake(6, 3, W - 12, 28);

    CGFloat wy = CGRectGetMaxY(_tabBar.frame);
    _prog.frame = CGRectMake(0, wy, W, 2.5);

    CGFloat barH = 38.0;
    _bottomBar.frame = CGRectMake(0, H - bot - barH, W, barH);
    CGFloat bw = W / 5.0;
    _fwdBtn.frame = CGRectMake(0, 0, bw * 0.72, barH);
    [_bottomBar viewWithTag:101].frame = CGRectMake(bw * 0.72, 0, bw * 1.14, barH);
    [_bottomBar viewWithTag:102].frame = CGRectMake(bw * 1.86, 0, bw * 1.18, barH);
    _uaBtn.frame = CGRectMake(bw * 3.04, 0, bw * 1.14, barH);
    [_bottomBar viewWithTag:104].frame = CGRectMake(bw * 4.18, 0, bw * 0.82, barH);

    _web.frame = CGRectMake(0, wy, W, H - bot - barH - wy);
}

- (NSString *)currentUA {
    return _desktopMode
        ? @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
        : @"Mozilla/5.0 (iPhone; CPU iPhone OS 15_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.6 Mobile/15E148 Safari/604.1";
}

- (void)loadURLString:(NSString *)urlStr {
    NSURL *u = [NSURL URLWithString:urlStr];
    if (!u) return;
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    [req setValue:[self currentUA] forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"ru-RU,ru;q=0.9,en;q=0.5" forHTTPHeaderField:@"Accept-Language"];
    [_web loadRequest:req];
}

- (void)tabChanged {
    [_searchField resignFirstResponder];
    NSInteger idx = _seg.selectedSegmentIndex;
    if (idx >= 0 && idx < (NSInteger)_tabURLs.count) {
        [self loadURLString:_tabURLs[(NSUInteger)idx]];
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf {
    [tf resignFirstResponder];
    NSString *q = [tf.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!q.length) return YES;
    if ([q hasPrefix:@"http://"] || [q hasPrefix:@"https://"]) {
        [self loadURLString:q];
    } else if ([q hasPrefix:@"4pda."]) {
        [self loadURLString:[@"https://" stringByAppendingString:q]];
    } else {
        // Fast Google site:4pda.to/forum search — finds exact phone firmware threads without CAPTCHA/search cooldown!
        NSString *fullQ = [NSString stringWithFormat:@"site:4pda.to/forum %@", q];
        NSString *enc = [fullQ stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
        [self loadURLString:[NSString stringWithFormat:@"https://www.google.com/search?q=%@", enc]];
    }
    return YES;
}

- (void)goBack { if ([_web canGoBack]) [_web goBack]; }
- (void)goForward { if ([_web canGoForward]) [_web goForward]; }
- (void)goReload { [_web reload]; }

- (void)openLogin {
    [self loadURLString:@"https://4pda.to/forum/index.php?act=auth"];
}

- (void)toggleDesktopMode {
    _desktopMode = !_desktopMode;
    [_uaBtn setTitle:(_desktopMode ? @"🖥 ПК" : @"📱 Моб") forState:UIControlStateNormal];
    NSString *js = _desktopMode
        ? @"document.cookie='deskver=1; path=/; max-age=31536000';"
        : @"document.cookie='deskver=0; path=/; max-age=0';";
    [_web evaluateJavaScript:js completionHandler:^(id r, NSError *e) {
        if (self->_web.URL.absoluteString.length) {
            [self loadURLString:self->_web.URL.absoluteString];
        }
    }];
}

- (NSMutableArray<NSDictionary *> *)savedBookmarks {
    NSArray *arr = [[NSUserDefaults standardUserDefaults] arrayForKey:k4PDABookmarksKey];
    return [arr isKindOfClass:[NSArray class]] ? [arr mutableCopy] : [NSMutableArray array];
}

- (void)saveCurrentBookmark {
    NSString *url = _web.URL.absoluteString;
    if (!url.length) return;
    NSString *title = _web.title.length ? _web.title : url;
    if (title.length > 46) title = [[title substringToIndex:45] stringByAppendingString:@"…"];
    NSMutableArray *list = [self savedBookmarks];
    for (NSDictionary *d in list) {
        if ([d[@"url"] isEqualToString:url]) {
            [self showToast:@"Уже есть в закладках"];
            return;
        }
    }
    [list insertObject:@{ @"title": title, @"url": url } atIndex:0];
    if (list.count > 12) [list removeLastObject];
    [[NSUserDefaults standardUserDefaults] setObject:list forKey:k4PDABookmarksKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self showToast:@"Тема сохранена в закладки ★"];
}

- (void)showToast:(NSString *)msg {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"4PDA" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:a animated:YES completion:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [a dismissViewControllerAnimated:YES completion:nil];
    });
}

- (void)showQuickMenu {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"4PDA · Разделы и Закладки"
                                                                message:@"Быстрый доступ к прошивкам и вашим темам"
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSArray<NSString *> *> *sections = @[
        @[ @"📱 Android — Прошивки", @"https://4pda.to/forum/index.php?showforum=268" ],
        @[ @"📱 Android — Устройства", @"https://4pda.to/forum/index.php?showforum=269" ],
        @[ @"📱 Android — Игры и Программы", @"https://4pda.to/forum/index.php?showforum=212" ],
        @[ @"🍏 Apple — iOS Прошивки и JB", @"https://4pda.to/forum/index.php?showforum=143" ],
        @[ @"🍏 Apple — iOS Устройства", @"https://4pda.to/forum/index.php?showforum=139" ],
        @[ @"🍏 Apple — iOS Игры и Софт", @"https://4pda.to/forum/index.php?showforum=140" ],
        @[ @"🔎 Поиск на самом 4PDA", @"https://4pda.to/forum/index.php?act=search" ],
        @[ @"📋 DevDB — Каталог моделей", @"https://4pda.to/devdb/" ]
    ];
    for (NSArray<NSString *> *item in sections) {
        [ac addAction:[UIAlertAction actionWithTitle:item[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self loadURLString:item[1]];
        }]];
    }
    NSArray<NSDictionary *> *saved = [self savedBookmarks];
    for (NSDictionary *bm in saved) {
        NSString *t = [NSString stringWithFormat:@"🔖 %@", bm[@"title"] ?: @"Тема"];
        NSString *u = bm[@"url"];
        if (u.length) {
            [ac addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [self loadURLString:u];
            }]];
        }
    }
    if (saved.count > 0) {
        [ac addAction:[UIAlertAction actionWithTitle:@"🗑 Очистить мои закладки" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:k4PDABookmarksKey];
            [[NSUserDefaults standardUserDefaults] synchronize];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)shareCurrentURL {
    NSURL *u = _web.URL;
    if (!u) return;
    UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:@[u] applicationActivities:nil];
    [self presentViewController:av animated:YES completion:nil];
}

- (void)observeValueForKeyPath:(NSString *)kp ofObject:(id)obj change:(NSDictionary *)ch context:(void *)ctx {
    if (obj == _web && [kp isEqualToString:@"estimatedProgress"]) {
        float p = (float)_web.estimatedProgress;
        _prog.hidden = (p >= 0.99f || p <= 0.0f);
        [_prog setProgress:p animated:YES];
    }
}

- (void)webView:(WKWebView *)w didFinishNavigation:(WKNavigation *)n {
    _backBtn.alpha = [w canGoBack] ? 1.0 : 0.45;
    _fwdBtn.alpha = [w canGoForward] ? 1.0 : 0.45;
}

- (WKWebView *)webView:(WKWebView *)w createWebViewWithConfiguration:(WKWebViewConfiguration *)c
   forNavigationAction:(WKNavigationAction *)act windowFeatures:(WKWindowFeatures *)f {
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

@interface FourPDA95AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation FourPDA95AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [FourPDA95VC new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([FourPDA95AppDelegate class]));
    }
}
