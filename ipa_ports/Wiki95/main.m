// Wiki 95 — Fast Native RU/EN Wikipedia Pocket Reader for iOS 10.0-12.5
#import <UIKit/UIKit.h>

@interface WikiTLS : NSObject <NSURLSessionDelegate>
+ (instancetype)shared;
+ (NSURLSession *)session;
@end
@implementation WikiTLS
+ (instancetype)shared { static WikiTLS *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (NSURLSession *)session {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
    c.timeoutIntervalForRequest = 14;
    return [NSURLSession sessionWithConfiguration:c delegate:[self shared] delegateQueue:nil];
}
- (void)URLSession:(NSURLSession *)s didReceiveChallenge:(NSURLAuthenticationChallenge *)ch
 completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))cb {
    if ([ch.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust] && ch.protectionSpace.serverTrust) {
        cb(NSURLSessionAuthChallengeUseCredential, [NSURLCredential credentialForTrust:ch.protectionSpace.serverTrust]); return;
    }
    cb(NSURLSessionAuthChallengePerformDefaultHandling, nil);
}
@end

@interface Wiki95VC : UIViewController <UITextFieldDelegate> @end
@implementation Wiki95VC {
    UITextField *_search;
    UITextView *_body;
    UILabel *_titleLbl;
    NSString *_lang;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
    _lang = @"ru";
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(12, 24, 150, 28)];
    hdr.text = @"📖 WIKI '95";
    hdr.font = [UIFont boldSystemFontOfSize:16];
    hdr.textColor = [UIColor colorWithRed:0.07 green:0.42 blue:0.22 alpha:1.0];
    [self.view addSubview:hdr];

    UIButton *langBtn = [self mkBtn:@"RU/EN" frame:CGRectMake(W - 156, 24, 62, 28) sel:@selector(toggleLang:)];
    UIButton *rndBtn = [self mkBtn:@"СЛУЧ." frame:CGRectMake(W - 88, 24, 76, 28) sel:@selector(loadRandom)];
    (void)langBtn; (void)rndBtn;

    _search = [[UITextField alloc] initWithFrame:CGRectMake(12, 58, W - 88, 34)];
    _search.backgroundColor = [UIColor whiteColor];
    _search.layer.cornerRadius = 9;
    _search.layer.borderWidth = 1.2;
    _search.layer.borderColor = [UIColor colorWithRed:0.48 green:0.82 blue:0.62 alpha:1.0].CGColor;
    _search.placeholder = @" Найти статью в Википедии...";
    _search.font = [UIFont systemFontOfSize:13.5];
    _search.returnKeyType = UIReturnKeySearch;
    _search.delegate = self;
    _search.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 34)];
    _search.leftViewMode = UITextFieldViewModeAlways;
    [self.view addSubview:_search];
    [self mkBtn:@"НАЙТИ" frame:CGRectMake(W - 70, 58, 58, 34) sel:@selector(doSearch)];

    _titleLbl = [[UILabel alloc] initWithFrame:CGRectMake(14, 100, W - 28, 30)];
    _titleLbl.font = [UIFont boldSystemFontOfSize:18];
    _titleLbl.textColor = [UIColor colorWithRed:0.06 green:0.35 blue:0.18 alpha:1.0];
    [self.view addSubview:_titleLbl];

    _body = [[UITextView alloc] initWithFrame:CGRectMake(12, 134, W - 24, H - 146)];
    _body.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.90];
    _body.layer.cornerRadius = 14;
    _body.layer.borderWidth = 1.2;
    _body.layer.borderColor = [UIColor colorWithRed:0.55 green:0.86 blue:0.68 alpha:1.0].CGColor;
    _body.font = [UIFont systemFontOfSize:14.5];
    _body.textColor = [UIColor colorWithRed:0.08 green:0.26 blue:0.16 alpha:1.0];
    _body.editable = NO;
    [self.view addSubview:_body];

    [self loadArticle:@"IPhone 5s"];
}
- (UIButton *)mkBtn:(NSString *)t frame:(CGRect)f sel:(SEL)s {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = f; b.backgroundColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0];
    b.layer.cornerRadius = 8; [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [b addTarget:self action:s forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
    return b;
}
- (void)toggleLang:(UIButton *)b {
    _lang = [_lang isEqualToString:@"ru"] ? @"en" : @"ru";
    [b setTitle:[_lang uppercaseString] forState:UIControlStateNormal];
    [self loadRandom];
}
- (BOOL)textFieldShouldReturn:(UITextField *)tf { [self doSearch]; return YES; }
- (void)doSearch {
    [_search resignFirstResponder];
    NSString *q = [_search.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (q.length) [self loadArticle:q];
}
- (void)loadRandom {
    _titleLbl.text = @"Загрузка случайной статьи...";
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://%@.wikipedia.org/api/rest_v1/page/random/summary", _lang]];
    [self fetchSummaryURL:u];
}
- (void)loadArticle:(NSString *)title {
    _titleLbl.text = [NSString stringWithFormat:@"Поиск «%@»...", title];
    NSString *enc = [[title stringByReplacingOccurrencesOfString:@" " withString:@"_"] stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://%@.wikipedia.org/api/rest_v1/page/summary/%@", _lang, enc]];
    [self fetchSummaryURL:u];
}
- (void)fetchSummaryURL:(NSURL *)u {
    NSURLSession *s = [WikiTLS session];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    [req setValue:@"Wiki95/1.0 (iOS 10.3.3)" forHTTPHeaderField:@"User-Agent"];
    [[s dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        [s finishTasksAndInvalidate];
        NSDictionary *d = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([d isKindOfClass:[NSDictionary class]] && [d[@"extract"] isKindOfClass:[NSString class]]) {
                _titleLbl.text = d[@"title"] ?: @"Wikipedia";
                _body.text = [NSString stringWithFormat:@"%@\n\n%@", d[@"description"] ?: @"", d[@"extract"]];
            } else {
                _titleLbl.text = @"Статья не найдена";
                _body.text = @"Попробуйте другое название или нажмите «СЛУЧ.»";
            }
        });
    }] resume];
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[Wiki95VC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
