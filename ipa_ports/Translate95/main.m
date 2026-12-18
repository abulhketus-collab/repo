// Translate95 — Direct Google Translate API (zero-key) for iOS 10.0-12.5
#import <UIKit/UIKit.h>

@interface TrTLS : NSObject <NSURLSessionDelegate>
+ (NSURLSession *)session;
@end
@implementation TrTLS
+ (instancetype)shared { static TrTLS *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (NSURLSession *)session {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
    c.timeoutIntervalForRequest = 15;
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

@interface Translate95VC : UIViewController @end
@implementation Translate95VC {
    UISegmentedControl *_langSeg;
    UITextView *_src;
    UITextView *_dst;
    NSArray<NSString *> *_codes;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.94 green:0.99 blue:0.96 alpha:1.0];
    _codes = @[ @"ru", @"en", @"de", @"fr", @"es", @"zh-CN", @"ja" ];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(12, 24, W - 24, 30)];
    hdr.text = @"🌐 Google Переводчик '95";
    hdr.font = [UIFont boldSystemFontOfSize:16];
    hdr.textColor = [UIColor colorWithRed:0.08 green:0.42 blue:0.24 alpha:1.0];
    [self.view addSubview:hdr];

    _langSeg = [[UISegmentedControl alloc] initWithItems:@[@"RU", @"EN", @"DE", @"FR", @"ES", @"ZH", @"JA"]];
    _langSeg.frame = CGRectMake(10, 60, W - 20, 30);
    _langSeg.selectedSegmentIndex = 0;
    _langSeg.tintColor = [UIColor colorWithRed:0.12 green:0.64 blue:0.36 alpha:1.0];
    [self.view addSubview:_langSeg];

    CGFloat boxH = (H - 180) / 2.0;
    _src = [[UITextView alloc] initWithFrame:CGRectMake(10, 100, W - 20, boxH)];
    _src.backgroundColor = [UIColor whiteColor];
    _src.layer.cornerRadius = 11;
    _src.layer.borderWidth = 1.2;
    _src.layer.borderColor = [UIColor colorWithRed:0.55 green:0.84 blue:0.66 alpha:1.0].CGColor;
    _src.font = [UIFont systemFontOfSize:15];
    _src.text = @"Hello iPhone 5s on iOS 10.3.3!";
    [self.view addSubview:_src];

    UIButton *go = [UIButton buttonWithType:UIButtonTypeSystem];
    go.frame = CGRectMake(10, 108 + boxH, W - 110, 40);
    go.backgroundColor = [UIColor colorWithRed:0.12 green:0.66 blue:0.38 alpha:1.0];
    go.layer.cornerRadius = 10;
    [go setTitle:@"ПЕРЕВЕСТИ (Google API)" forState:UIControlStateNormal];
    [go setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    go.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [go addTarget:self action:@selector(doTranslate) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:go];

    UIButton *cp = [UIButton buttonWithType:UIButtonTypeSystem];
    cp.frame = CGRectMake(W - 92, 108 + boxH, 82, 40);
    cp.backgroundColor = [UIColor whiteColor];
    cp.layer.cornerRadius = 10;
    cp.layer.borderWidth = 1.2;
    cp.layer.borderColor = [UIColor colorWithRed:0.12 green:0.66 blue:0.38 alpha:1.0].CGColor;
    [cp setTitle:@"Копировать" forState:UIControlStateNormal];
    [cp setTitleColor:[UIColor colorWithRed:0.08 green:0.42 blue:0.24 alpha:1.0] forState:UIControlStateNormal];
    cp.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [cp addTarget:self action:@selector(copyOut) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:cp];

    _dst = [[UITextView alloc] initWithFrame:CGRectMake(10, 156 + boxH, W - 20, boxH)];
    _dst.editable = NO;
    _dst.backgroundColor = [UIColor colorWithRed:0.90 green:0.98 blue:0.93 alpha:1.0];
    _dst.layer.cornerRadius = 11;
    _dst.layer.borderWidth = 1.2;
    _dst.layer.borderColor = [UIColor colorWithRed:0.55 green:0.84 blue:0.66 alpha:1.0].CGColor;
    _dst.font = [UIFont systemFontOfSize:15];
    _dst.textColor = [UIColor colorWithRed:0.06 green:0.24 blue:0.14 alpha:1.0];
    [self.view addSubview:_dst];
}
- (void)copyOut {
    if (_dst.text.length) [UIPasteboard generalPasteboard].string = _dst.text;
}
- (void)doTranslate {
    [_src resignFirstResponder];
    NSString *text = [_src.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!text.length) return;
    _dst.text = @"Перевод...";
    NSString *tl = _codes[(NSUInteger)_langSeg.selectedSegmentIndex];
    NSString *enc = [text stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSString *u = [NSString stringWithFormat:@"https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=%@&dt=t&q=%@", tl, enc];
    NSURLSession *s = [TrTLS session];
    [[s dataTaskWithURL:[NSURL URLWithString:u] completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        [s finishTasksAndInvalidate];
        NSMutableString *out = [NSMutableString string];
        if (!e && d.length > 0) {
            id j = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
            if ([j isKindOfClass:[NSArray class]] && [(NSArray *)j count] > 0 && [j[0] isKindOfClass:[NSArray class]]) {
                for (id seg in j[0]) {
                    if ([seg isKindOfClass:[NSArray class]] && [(NSArray *)seg count] > 0 && [seg[0] isKindOfClass:[NSString class]]) {
                        [out appendString:seg[0]];
                    }
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_dst.text = out.length ? out : @"Ошибка перевода — проверьте интернет.";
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
    self.window.rootViewController = [Translate95VC new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class])); } }
