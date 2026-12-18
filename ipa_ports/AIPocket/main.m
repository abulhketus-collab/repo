// AI Pocket — Zero-API-Key Free AI Chat Port for iOS 10.0-12.5 (Pollinations + OpenRouter)
#import <UIKit/UIKit.h>

@interface AITLS : NSObject <NSURLSessionDelegate>
+ (instancetype)shared;
+ (NSURLSession *)session;
@end
@implementation AITLS
+ (instancetype)shared { static AITLS *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (NSURLSession *)session {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
    c.timeoutIntervalForRequest = 30;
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

@interface AIPocketVC : UIViewController <UITextFieldDelegate> @end
@implementation AIPocketVC {
    UITextView *_chatView;
    UITextField *_input;
    UIButton *_sendBtn;
    NSMutableString *_log;
    CGFloat _kbHeight;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
    _log = [NSMutableString stringWithString:@"★ AI POCKET '95 (iOS 10.3.3 Port)\nБесплатный ИИ-чат без API-ключа! Напишите любой вопрос ниже.\n\n"];

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(12, 24, 210, 30)];
    hdr.text = @"🤖 AI POCKET '95";
    hdr.font = [UIFont boldSystemFontOfSize:16];
    hdr.textColor = [UIColor colorWithRed:0.07 green:0.42 blue:0.22 alpha:1.0];
    [self.view addSubview:hdr];

    UIButton *clr = [UIButton buttonWithType:UIButtonTypeSystem];
    clr.frame = CGRectMake(self.view.bounds.size.width - 84, 24, 72, 28);
    clr.backgroundColor = [UIColor whiteColor];
    clr.layer.cornerRadius = 8;
    clr.layer.borderWidth = 1.2;
    clr.layer.borderColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0].CGColor;
    [clr setTitle:@"ОЧИСТИТЬ" forState:UIControlStateNormal];
    [clr setTitleColor:[UIColor colorWithRed:0.08 green:0.44 blue:0.24 alpha:1.0] forState:UIControlStateNormal];
    clr.titleLabel.font = [UIFont boldSystemFontOfSize:10.5];
    [clr addTarget:self action:@selector(clearChat) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:clr];

    _chatView = [[UITextView alloc] initWithFrame:CGRectZero];
    _chatView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.90];
    _chatView.layer.cornerRadius = 12;
    _chatView.layer.borderWidth = 1.5;
    _chatView.layer.borderColor = [UIColor colorWithRed:0.55 green:0.86 blue:0.68 alpha:1.0].CGColor;
    _chatView.font = [UIFont systemFontOfSize:14];
    _chatView.textColor = [UIColor colorWithRed:0.06 green:0.26 blue:0.14 alpha:1.0];
    _chatView.editable = NO;
    _chatView.text = _log;
    [self.view addSubview:_chatView];

    _input = [[UITextField alloc] initWithFrame:CGRectZero];
    _input.backgroundColor = [UIColor whiteColor];
    _input.layer.cornerRadius = 10;
    _input.layer.borderWidth = 1.4;
    _input.layer.borderColor = [UIColor colorWithRed:0.18 green:0.68 blue:0.40 alpha:0.9].CGColor;
    _input.placeholder = @" Спросите ИИ о чём угодно...";
    _input.font = [UIFont systemFontOfSize:14];
    _input.returnKeyType = UIReturnKeySend;
    _input.delegate = self;
    _input.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 36)];
    _input.leftViewMode = UITextFieldViewModeAlways;
    [self.view addSubview:_input];

    _sendBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _sendBtn.backgroundColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0];
    _sendBtn.layer.cornerRadius = 10;
    [_sendBtn setTitle:@"▶" forState:UIControlStateNormal];
    [_sendBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _sendBtn.titleLabel.font = [UIFont boldSystemFontOfSize:18];
    [_sendBtn addTarget:self action:@selector(sendMessage) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_sendBtn];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(kbChanged:) name:UIKeyboardWillChangeFrameNotification object:nil];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    CGFloat botY = H - _kbHeight - 48;
    _chatView.frame = CGRectMake(10, 60, W - 20, MAX(120, botY - 68));
    _input.frame = CGRectMake(10, botY, W - 74, 38);
    _sendBtn.frame = CGRectMake(W - 58, botY, 48, 38);
}

- (void)kbChanged:(NSNotification *)n {
    CGRect r = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    _kbHeight = MAX(0, self.view.bounds.size.height - r.origin.y);
    [self.view setNeedsLayout];
}

- (void)clearChat {
    [_log setString:@"★ Чат очищен. Задайте вопрос!\n\n"];
    _chatView.text = _log;
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf { [self sendMessage]; return YES; }

- (void)sendMessage {
    NSString *msg = [_input.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!msg.length) return;
    _input.text = @"";
    [_input resignFirstResponder];

    [_log appendFormat:@"Вы: %@\nИИ: думает...\n\n", msg];
    _chatView.text = _log;
    [_chatView scrollRangeToVisible:NSMakeRange(_log.length - 1, 1)];
    _sendBtn.enabled = NO;

    NSString *enc = [msg stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://text.pollinations.ai/%@", enc]];
    NSURLSession *s = [AITLS session];
    [[s dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *err) {
        [s finishTasksAndInvalidate];
        NSString *reply = data.length ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        if (!reply.length) reply = [NSString stringWithFormat:@"Ошибка сети: %@", err.localizedDescription ?: @"нет ответа"];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSRange ph = [_log rangeOfString:@"ИИ: думает..." options:NSBackwardsSearch];
            if (ph.location != NSNotFound) [_log replaceCharactersInRange:ph withString:[NSString stringWithFormat:@"ИИ: %@", reply]];
            else [_log appendFormat:@"ИИ: %@\n\n", reply];
            _chatView.text = _log;
            [_chatView scrollRangeToVisible:NSMakeRange(_log.length - 1, 1)];
            _sendBtn.enabled = YES;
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
    self.window.rootViewController = [[AIPocketVC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
