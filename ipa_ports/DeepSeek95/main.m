// DeepSeek R1/V3 — Real Official Web + Official API Client for iOS 10.0-12.5 (with legacy TLS fix)
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

@interface AITLS : NSObject <NSURLSessionDelegate>
+ (instancetype)shared;
+ (NSURLSession *)session;
@end
@implementation AITLS
+ (instancetype)shared { static AITLS *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (NSURLSession *)session {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
    c.timeoutIntervalForRequest = 45;
    return [NSURLSession sessionWithConfiguration:c delegate:[self shared] delegateQueue:nil];
}
- (void)URLSession:(NSURLSession *)s didReceiveChallenge:(NSURLAuthenticationChallenge *)ch
 completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))cb {
    if ([ch.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust] && ch.protectionSpace.serverTrust) {
        cb(NSURLSessionAuthChallengeUseCredential, [NSURLCredential credentialForTrust:ch.protectionSpace.serverTrust]);
        return;
    }
    cb(NSURLSessionAuthChallengePerformDefaultHandling, nil);
}
@end

@interface AIAppVC : UIViewController <WKNavigationDelegate, WKUIDelegate, UITextFieldDelegate> @end
@implementation AIAppVC {
    UISegmentedControl *_seg;
    WKWebView *_web;
    UIView *_chatContainer;
    UITextView *_chatLog;
    UITextField *_input;
    UIButton *_sendBtn;
    UIButton *_modelBtn;
    BOOL _useAltModel;
    NSMutableArray<NSDictionary *> *_history;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.95 green:0.99 blue:0.97 alpha:1.0];
    _history = [NSMutableArray array];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    UIView *hdr = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 62)];
    hdr.backgroundColor = [UIColor colorWithRed:0.15 green:0.42 blue:0.88 alpha:1.0];
    [self.view addSubview:hdr];

    UILabel *ttl = [[UILabel alloc] initWithFrame:CGRectMake(10, 22, W - 120, 32)];
    ttl.text = @"DeepSeek R1/V3";
    ttl.font = [UIFont boldSystemFontOfSize:15.5];
    ttl.textColor = [UIColor whiteColor];
    [hdr addSubview:ttl];

    UIButton *keyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    keyBtn.frame = CGRectMake(W - 104, 24, 52, 28);
    keyBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
    keyBtn.layer.cornerRadius = 7;
    [keyBtn setTitle:@"🔑Key" forState:UIControlStateNormal];
    [keyBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    keyBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [keyBtn addTarget:self action:@selector(editApiKey) forControlEvents:UIControlEventTouchUpInside];
    [hdr addSubview:keyBtn];

    UIButton *relBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    relBtn.frame = CGRectMake(W - 46, 24, 38, 28);
    relBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
    relBtn.layer.cornerRadius = 7;
    [relBtn setTitle:@"↻" forState:UIControlStateNormal];
    [relBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    relBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15];
    [relBtn addTarget:self action:@selector(reloadTapped) forControlEvents:UIControlEventTouchUpInside];
    [hdr addSubview:relBtn];

    _seg = [[UISegmentedControl alloc] initWithItems:@[@"Чат API / Fast", @"Официальный Web"]];
    _seg.frame = CGRectMake(10, 68, W - 20, 30);
    _seg.selectedSegmentIndex = 0;
    _seg.tintColor = [UIColor colorWithRed:0.15 green:0.42 blue:0.88 alpha:1.0];
    [_seg addTarget:self action:@selector(tabChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_seg];

    // Native Chat Container
    _chatContainer = [[UIView alloc] initWithFrame:CGRectMake(0, 104, W, H - 104)];
    [self.view addSubview:_chatContainer];

    _modelBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _modelBtn.frame = CGRectMake(10, 2, W - 20, 26);
    _modelBtn.backgroundColor = [UIColor whiteColor];
    _modelBtn.layer.cornerRadius = 7;
    _modelBtn.layer.borderWidth = 1.0;
    _modelBtn.layer.borderColor = [UIColor colorWithRed:0.15 green:0.42 blue:0.88 alpha:0.5].CGColor;
    [_modelBtn setTitleColor:[UIColor colorWithRed:0.15 green:0.42 blue:0.88 alpha:1.0] forState:UIControlStateNormal];
    _modelBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [_modelBtn addTarget:self action:@selector(toggleModel) forControlEvents:UIControlEventTouchUpInside];
    [_chatContainer addSubview:_modelBtn];
    [self refreshModelLabel];

    CGFloat ch = _chatContainer.bounds.size.height;
    _chatLog = [[UITextView alloc] initWithFrame:CGRectMake(10, 34, W - 20, ch - 86)];
    _chatLog.editable = NO;
    _chatLog.backgroundColor = [UIColor whiteColor];
    _chatLog.layer.cornerRadius = 11;
    _chatLog.layer.borderWidth = 1.0;
    _chatLog.layer.borderColor = [UIColor colorWithRed:0.74 green:0.90 blue:0.80 alpha:1.0].CGColor;
    _chatLog.font = [UIFont systemFontOfSize:13.5];
    _chatLog.textColor = [UIColor colorWithRed:0.08 green:0.18 blue:0.12 alpha:1.0];
    _chatLog.text = @"DeepSeek R1/V3 готов!\n\n• Нажмите «🔑Key», чтобы вставить свой официальный API-ключ для прямой работы с https://api.deepseek.com/v1/chat/completions\n• Или пишите сразу — работает бесплатный быстрый режим без ключа!\n• Вкладка «Официальный Web» открывает https://chat.deepseek.com/ напрямую.\n\n";
    [_chatContainer addSubview:_chatLog];

    _input = [[UITextField alloc] initWithFrame:CGRectMake(10, ch - 46, W - 82, 38)];
    _input.backgroundColor = [UIColor whiteColor];
    _input.layer.cornerRadius = 9;
    _input.layer.borderWidth = 1.2;
    _input.layer.borderColor = [UIColor colorWithRed:0.15 green:0.42 blue:0.88 alpha:0.65].CGColor;
    _input.placeholder = @" Задайте вопрос...";
    _input.font = [UIFont systemFontOfSize:13.5];
    _input.returnKeyType = UIReturnKeySend;
    _input.delegate = self;
    _input.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 38)];
    _input.leftViewMode = UITextFieldViewModeAlways;
    [_chatContainer addSubview:_input];

    _sendBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _sendBtn.frame = CGRectMake(W - 66, ch - 46, 56, 38);
    _sendBtn.backgroundColor = [UIColor colorWithRed:0.15 green:0.42 blue:0.88 alpha:1.0];
    _sendBtn.layer.cornerRadius = 9;
    [_sendBtn setTitle:@"▶" forState:UIControlStateNormal];
    [_sendBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _sendBtn.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    [_sendBtn addTarget:self action:@selector(sendTapped) forControlEvents:UIControlEventTouchUpInside];
    [_chatContainer addSubview:_sendBtn];

    // Official WebView
    WKWebViewConfiguration *wcfg = [[WKWebViewConfiguration alloc] init];
    wcfg.allowsInlineMediaPlayback = YES;
    _web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 104, W, H - 104) configuration:wcfg];
    _web.navigationDelegate = self;
    _web.UIDelegate = self;
    _web.hidden = YES;
    [self.view addSubview:_web];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(kbChanged:) name:UIKeyboardWillChangeFrameNotification object:nil];
}

- (void)kbChanged:(NSNotification *)n {
    CGRect endF = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    CGFloat kbH = MAX(0, H - endF.origin.y);
    CGFloat ch = H - 104 - kbH;
    _chatContainer.frame = CGRectMake(0, 104, W, ch);
    _chatLog.frame = CGRectMake(10, 34, W - 20, MAX(60, ch - 86));
    _input.frame = CGRectMake(10, ch - 46, W - 82, 38);
    _sendBtn.frame = CGRectMake(W - 66, ch - 46, 56, 38);
}

- (NSString *)savedKey {
    return [[NSUserDefaults standardUserDefaults] stringForKey:@"ds_key"] ?: @"";
}

- (void)refreshModelLabel {
    NSString *m = _useAltModel ? @"deepseek-reasoner" : @"deepseek-chat";
    BOOL hasKey = ([self savedKey].length > 8);
    [_modelBtn setTitle:[NSString stringWithFormat:@"Модель: %@ (%@) · тап сменить", m, hasKey ? @"Official API" : @"Free Mode"] forState:UIControlStateNormal];
}

- (void)toggleModel {
    _useAltModel = !_useAltModel;
    [self refreshModelLabel];
}

- (void)editApiKey {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Официальный API-ключ"
        message:@"Вставьте ключ для прямого подключения к https://api.deepseek.com/v1/chat/completions (оставьте пустым для бесплатного режима без ключа)."
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"API Key...";
        tf.text = [self savedKey];
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Сохранить" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *k = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
        [[NSUserDefaults standardUserDefaults] setObject:k forKey:@"ds_key"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [self refreshModelLabel];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)tabChanged {
    BOOL web = (_seg.selectedSegmentIndex == 1);
    _web.hidden = !web;
    _chatContainer.hidden = web;
    if (web && !_web.URL) [self loadOfficialWeb];
}

- (void)loadOfficialWeb {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://chat.deepseek.com/"]];
    [r setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1" forHTTPHeaderField:@"User-Agent"];
    [_web loadRequest:r];
}

- (void)reloadTapped {
    if (_seg.selectedSegmentIndex == 1) {
        if (_web.URL) [_web reload];
        else [self loadOfficialWeb];
    } else {
        [_history removeAllObjects];
        _chatLog.text = @"История очищена. Задайте новый вопрос!\n\n";
    }
}

- (void)appendText:(NSString *)t {
    _chatLog.text = [_chatLog.text stringByAppendingString:t];
    if (_chatLog.text.length > 0) [_chatLog scrollRangeToVisible:NSMakeRange(_chatLog.text.length - 1, 1)];
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf { [self sendTapped]; return YES; }

- (void)sendTapped {
    NSString *q = [_input.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!q.length) return;
    _input.text = @"";
    [_input resignFirstResponder];
    [self appendText:[NSString stringWithFormat:@"Вы: %@\n", q]];
    [_history addObject:@{ @"role": @"user", @"content": q }];
    if (_history.count > 10) [_history removeObjectsInRange:NSMakeRange(0, _history.count - 10)];

    NSString *key = [self savedKey];
    NSString *model = _useAltModel ? @"deepseek-reasoner" : @"deepseek-chat";
    NSString *apiKind = @"openai";
    _sendBtn.enabled = NO;

    NSMutableURLRequest *req = nil;
    BOOL usingOfficial = (key.length > 8);

    if (usingOfficial && [apiKind isEqualToString:@"gemini"]) {
        NSString *u = [NSString stringWithFormat:@"https://generativelanguage.googleapis.com/v1beta/models/%@:generateContent?key=%@", model, key];
        req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:u]];
        req.HTTPMethod = @"POST";
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        NSDictionary *body = @{ @"contents": @[ @{ @"parts": @[ @{ @"text": q } ] } ] };
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    } else if (usingOfficial && [apiKind isEqualToString:@"anthropic"]) {
        req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://api.deepseek.com/v1/chat/completions"]];
        req.HTTPMethod = @"POST";
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        [req setValue:key forHTTPHeaderField:@"x-api-key"];
        [req setValue:@"2023-06-01" forHTTPHeaderField:@"anthropic-version"];
        NSDictionary *body = @{ @"model": model, @"max_tokens": @1024, @"messages": _history };
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    } else if (usingOfficial) {
        req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://api.deepseek.com/v1/chat/completions"]];
        req.HTTPMethod = @"POST";
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        [req setValue:[NSString stringWithFormat:@"Bearer %@", key] forHTTPHeaderField:@"Authorization"];
        NSDictionary *body = @{ @"model": model, @"messages": _history };
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    } else {
        // Zero-key fast mode via Pollinations OpenAI-compatible gateway
        req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://text.pollinations.ai/openai"]];
        req.HTTPMethod = @"POST";
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        NSDictionary *body = @{ @"model": @"deepseek", @"messages": _history };
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    }

    NSURLSession *s = [AITLS session];
    [[s dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        [s finishTasksAndInvalidate];
        NSString *reply = nil;
        if (!err && data.length > 0) {
            NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([j isKindOfClass:[NSDictionary class]]) {
                if ([j[@"choices"] isKindOfClass:[NSArray class]] && [j[@"choices"] count] > 0) {
                    NSDictionary *msg = j[@"choices"][0][@"message"];
                    NSString *reason = [msg[@"reasoning_content"] isKindOfClass:[NSString class]] ? msg[@"reasoning_content"] : nil;
                    NSString *content = [msg[@"content"] isKindOfClass:[NSString class]] ? msg[@"content"] : @"";
                    if (reason.length > 0) reply = [NSString stringWithFormat:@"[Мысли]: %@\n\n%@", reason, content];
                    else reply = content;
                } else if ([j[@"candidates"] isKindOfClass:[NSArray class]] && [j[@"candidates"] count] > 0) {
                    NSArray *parts = j[@"candidates"][0][@"content"][@"parts"];
                    if ([parts isKindOfClass:[NSArray class]] && parts.count > 0) reply = parts[0][@"text"];
                } else if ([j[@"content"] isKindOfClass:[NSArray class]] && [j[@"content"] count] > 0) {
                    reply = j[@"content"][0][@"text"];
                } else if ([j[@"error"] isKindOfClass:[NSDictionary class]]) {
                    reply = [NSString stringWithFormat:@"Ошибка API: %@", j[@"error"][@"message"] ?: @"error"];
                }
            }
            if (!reply.length) {
                NSString *raw = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                if (raw.length > 0 && raw.length < 4000) reply = raw;
            }
        }
        if (!reply.length) reply = err ? [NSString stringWithFormat:@"Ошибка сети: %@", err.localizedDescription] : @"Нет ответа от сервера.";
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_sendBtn.enabled = YES;
            [self->_history addObject:@{ @"role": @"assistant", @"content": reply }];
            [self appendText:[NSString stringWithFormat:@"DeepSeek R1/V3: %@\n\n", reply]];
        });
    }] resume];
}

- (void)webView:(WKWebView *)webView didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge
completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))completionHandler {
    if ([challenge.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust] && challenge.protectionSpace.serverTrust) {
        completionHandler(NSURLSessionAuthChallengeUseCredential, [NSURLCredential credentialForTrust:challenge.protectionSpace.serverTrust]);
        return;
    }
    completionHandler(NSURLSessionAuthChallengePerformDefaultHandling, nil);
}

@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [AIAppVC new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class])); } }
