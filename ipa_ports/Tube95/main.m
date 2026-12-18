// Tube95 — Native YouTube Legacy Port for iOS 10.0-12.5 via Invidious/Piped + AVPlayer
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>

@interface LegacyTLS : NSObject <NSURLSessionDelegate>
+ (instancetype)shared;
+ (NSURLSession *)session;
@end
@implementation LegacyTLS
+ (instancetype)shared { static LegacyTLS *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (NSURLSession *)session {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
    c.timeoutIntervalForRequest = 14;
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

@interface Tube95VC : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate> @end
@implementation Tube95VC {
    UITextField *_search;
    UITableView *_table;
    UILabel *_status;
    NSArray<NSDictionary *> *_videos;
    NSArray<NSString *> *_instances;
    NSInteger _instIdx;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
    _instances = @[
        @"https://inv.nadeko.net",
        @"https://invidious.nerdvpn.de",
        @"https://yt.artemislena.eu",
        @"https://invidious.f5.si"
    ];
    _instIdx = 0;

    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(12, 24, W - 110, 30)];
    hdr.text = @"▶ TUBE '95 (YouTube Port)";
    hdr.font = [UIFont boldSystemFontOfSize:15];
    hdr.textColor = [UIColor colorWithRed:0.07 green:0.42 blue:0.22 alpha:1.0];
    [self.view addSubview:hdr];

    UIButton *srv = [UIButton buttonWithType:UIButtonTypeSystem];
    srv.frame = CGRectMake(W - 92, 24, 80, 28);
    srv.backgroundColor = [UIColor whiteColor];
    srv.layer.cornerRadius = 8;
    srv.layer.borderWidth = 1.2;
    srv.layer.borderColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0].CGColor;
    [srv setTitle:@"СЕРВЕР ↻" forState:UIControlStateNormal];
    [srv setTitleColor:[UIColor colorWithRed:0.08 green:0.44 blue:0.24 alpha:1.0] forState:UIControlStateNormal];
    srv.titleLabel.font = [UIFont boldSystemFontOfSize:10.5];
    [srv addTarget:self action:@selector(nextServer) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:srv];

    _search = [[UITextField alloc] initWithFrame:CGRectMake(10, 60, W - 82, 34)];
    _search.backgroundColor = [UIColor whiteColor];
    _search.layer.cornerRadius = 9;
    _search.layer.borderWidth = 1.2;
    _search.layer.borderColor = [UIColor colorWithRed:0.48 green:0.82 blue:0.62 alpha:1.0].CGColor;
    _search.placeholder = @" Поиск видео на YouTube...";
    _search.font = [UIFont systemFontOfSize:13.5];
    _search.returnKeyType = UIReturnKeySearch;
    _search.delegate = self;
    _search.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 34)];
    _search.leftViewMode = UITextFieldViewModeAlways;
    [self.view addSubview:_search];

    UIButton *go = [UIButton buttonWithType:UIButtonTypeSystem];
    go.frame = CGRectMake(W - 66, 60, 56, 34);
    go.backgroundColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0];
    go.layer.cornerRadius = 9;
    [go setTitle:@"НАЙТИ" forState:UIControlStateNormal];
    [go setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    go.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [go addTarget:self action:@selector(doSearch) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:go];

    _status = [[UILabel alloc] initWithFrame:CGRectMake(12, 98, W - 24, 18)];
    _status.font = [UIFont systemFontOfSize:11];
    _status.textColor = [UIColor colorWithRed:0.20 green:0.50 blue:0.32 alpha:1.0];
    [self.view addSubview:_status];

    _table = [[UITableView alloc] initWithFrame:CGRectMake(0, 120, W, H - 120) style:UITableViewStylePlain];
    _table.backgroundColor = [UIColor clearColor];
    _table.dataSource = self; _table.delegate = self;
    _table.rowHeight = 68;
    [self.view addSubview:_table];

    [self fetchEndpoint:@"/api/v1/trending?region=RU" label:@"Популярное"];
}

- (void)nextServer {
    _instIdx = (_instIdx + 1) % (NSInteger)_instances.count;
    _status.text = [NSString stringWithFormat:@"Сервер: %@", _instances[(NSUInteger)_instIdx]];
    if (_search.text.length) [self doSearch];
    else [self fetchEndpoint:@"/api/v1/trending?region=RU" label:@"Популярное"];
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf { [tf resignFirstResponder]; [self doSearch]; return YES; }

- (void)doSearch {
    [_search resignFirstResponder];
    NSString *q = [_search.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!q.length) return;
    NSString *enc = [q stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    [self fetchEndpoint:[NSString stringWithFormat:@"/api/v1/search?q=%@&type=video", enc] label:q];
}

- (void)fetchEndpoint:(NSString *)path label:(NSString *)lbl {
    NSString *base = _instances[(NSUInteger)_instIdx];
    _status.text = [NSString stringWithFormat:@"Загрузка «%@» (%@)...", lbl, [NSURL URLWithString:base].host];
    NSURL *u = [NSURL URLWithString:[base stringByAppendingString:path]];
    NSURLSession *s = [LegacyTLS session];
    [[s dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        [s finishTasksAndInvalidate];
        id parsed = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([parsed isKindOfClass:[NSArray class]] && [(NSArray *)parsed count] > 0) {
                _videos = (NSArray *)parsed;
                _status.text = [NSString stringWithFormat:@"Найдено %lu видео · %@ (нажмите для просмотра)", (unsigned long)_videos.count, [NSURL URLWithString:base].host];
                [_table reloadData];
            } else {
                _status.text = @"Сервер занят — нажмите «СЕРВЕР ↻» для переключения зеркала";
            }
        });
    }] resume];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_videos.count; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"V"];
    if (!c) {
        c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"V"];
        c.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.86];
        c.textLabel.font = [UIFont boldSystemFontOfSize:13];
        c.textLabel.textColor = [UIColor colorWithRed:0.06 green:0.30 blue:0.16 alpha:1.0];
        c.textLabel.numberOfLines = 2;
        c.detailTextLabel.font = [UIFont systemFontOfSize:11];
        c.detailTextLabel.textColor = [UIColor colorWithRed:0.24 green:0.52 blue:0.36 alpha:1.0];
    }
    NSDictionary *v = _videos[(NSUInteger)ip.row];
    c.textLabel.text = [v[@"title"] isKindOfClass:[NSString class]] ? v[@"title"] : @"Видео";
    NSString *author = [v[@"author"] isKindOfClass:[NSString class]] ? v[@"author"] : @"";
    NSInteger sec = [v[@"lengthSeconds"] respondsToSelector:@selector(integerValue)] ? [v[@"lengthSeconds"] integerValue] : 0;
    c.detailTextLabel.text = [NSString stringWithFormat:@"%@  ·  %ld:%02ld", author, (long)(sec/60), (long)(sec%60)];
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *v = _videos[(NSUInteger)ip.row];
    NSString *vid = [v[@"videoId"] isKindOfClass:[NSString class]] ? v[@"videoId"] : @"";
    if (!vid.length) return;
    NSString *base = _instances[(NSUInteger)_instIdx];
    _status.text = @"Получение MP4/HLS потока...";
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"%@/api/v1/videos/%@", base, vid]];
    NSURLSession *s = [LegacyTLS session];
    [[s dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        [s finishTasksAndInvalidate];
        NSDictionary *d = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        NSString *playURL = nil;
        if ([d isKindOfClass:[NSDictionary class]]) {
            NSArray *fmts = d[@"formatStreams"];
            if ([fmts isKindOfClass:[NSArray class]] && fmts.count) {
                playURL = fmts.lastObject[@"url"];
            }
            if (!playURL.length && [d[@"hlsUrl"] isKindOfClass:[NSString class]]) playURL = d[@"hlsUrl"];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (playURL.length) {
                _status.text = @"Воспроизведение...";
                AVPlayerViewController *pvc = [[AVPlayerViewController alloc] init];
                pvc.player = [AVPlayer playerWithURL:[NSURL URLWithString:playURL]];
                [self presentViewController:pvc animated:YES completion:^{ [pvc.player play]; }];
            } else {
                _status.text = @"Поток недоступен на этом зеркале — попробуйте другой «СЕРВЕР ↻»";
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
    self.window.rootViewController = [[Tube95VC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
