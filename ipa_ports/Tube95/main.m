// Tube95 v2.0 — Direct YouTube Servers Client for iOS 10.0-12.5
// Searches directly via YouTube Innertube (youtubei.googleapis.com / www.youtube.com) + Piped fallback
// Plays via YouTube Embed/Mobile WKWebView + Native AVPlayer (direct Innertube player) with iOS 10.3.3 TLS fix
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <WebKit/WebKit.h>

@interface TubeTLS : NSObject <NSURLSessionDelegate>
+ (instancetype)shared;
+ (NSURLSession *)sessionWithTimeout:(NSTimeInterval)t;
@end
@implementation TubeTLS
+ (instancetype)shared { static TubeTLS *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (NSURLSession *)sessionWithTimeout:(NSTimeInterval)t {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
    c.timeoutIntervalForRequest = t;
    c.timeoutIntervalForResource = t + 8;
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

static NSString *YTExtractText(id obj) {
    if (![obj isKindOfClass:[NSDictionary class]]) return @"";
    NSString *s = obj[@"simpleText"];
    if ([s isKindOfClass:[NSString class]] && s.length) return s;
    NSArray *runs = obj[@"runs"];
    if ([runs isKindOfClass:[NSArray class]]) {
        NSMutableString *out = [NSMutableString string];
        for (id r in runs) {
            if ([r isKindOfClass:[NSDictionary class]] && [r[@"text"] isKindOfClass:[NSString class]]) {
                [out appendString:r[@"text"]];
            }
        }
        return out;
    }
    return @"";
}

static void YTWalkVideos(id obj, NSMutableArray<NSDictionary *> *out, NSMutableSet<NSString *> *seen) {
    if (out.count >= 40) return;
    if ([obj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *d = (NSDictionary *)obj;
        NSDictionary *vr = d[@"videoRenderer"] ?: d[@"compactVideoRenderer"];
        if ([vr isKindOfClass:[NSDictionary class]]) {
            NSString *vid = vr[@"videoId"];
            if ([vid isKindOfClass:[NSString class]] && vid.length >= 8 && ![seen containsObject:vid]) {
                NSString *title = YTExtractText(vr[@"title"]);
                if (title.length > 0) {
                    [seen addObject:vid];
                    NSString *author = YTExtractText(vr[@"ownerText"]);
                    if (!author.length) author = YTExtractText(vr[@"shortBylineText"]);
                    if (!author.length) author = YTExtractText(vr[@"longBylineText"]);
                    NSString *dur = YTExtractText(vr[@"lengthText"]);
                    NSString *views = YTExtractText(vr[@"shortViewCountText"]);
                    if (!views.length) views = YTExtractText(vr[@"viewCountText"]);
                    [out addObject:@{
                        @"videoId": vid,
                        @"title": title,
                        @"author": author.length ? author : @"YouTube",
                        @"duration": dur ?: @"",
                        @"views": views ?: @"",
                        @"thumb": [NSString stringWithFormat:@"https://i.ytimg.com/vi/%@/mqdefault.jpg", vid]
                    }];
                }
            }
        }
        for (id val in [d allValues]) YTWalkVideos(val, out, seen);
    } else if ([obj isKindOfClass:[NSArray class]]) {
        for (id val in (NSArray *)obj) YTWalkVideos(val, out, seen);
    }
}

#pragma mark - In-App Direct YouTube Player (WKWebView + Native AVPlayer)

@interface TubePlayerVC : UIViewController <WKNavigationDelegate>
@property (nonatomic, strong) NSDictionary *video;
@property (nonatomic, copy) NSString *visitorData;
@end

@implementation TubePlayerVC {
    WKWebView *_web;
    UILabel *_info;
    UISegmentedControl *_modeSeg;
    BOOL _loadedMobile;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.06 green:0.10 blue:0.08 alpha:1.0];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 20, W, 42)];
    bar.backgroundColor = [UIColor colorWithRed:0.08 green:0.48 blue:0.26 alpha:1.0];
    [self.view addSubview:bar];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(6, 5, 72, 32);
    close.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.20];
    close.layer.cornerRadius = 8;
    [close setTitle:@"✕ Назад" forState:UIControlStateNormal];
    [close setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:close];

    _modeSeg = [[UISegmentedControl alloc] initWithItems:@[@"Embed", @"m.YT", @"AVPlayer"]];
    _modeSeg.frame = CGRectMake(86, 7, W - 94, 28);
    _modeSeg.selectedSegmentIndex = 0;
    _modeSeg.tintColor = [UIColor whiteColor];
    [_modeSeg addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
    [bar addSubview:_modeSeg];

    WKWebViewConfiguration *wcfg = [[WKWebViewConfiguration alloc] init];
    wcfg.allowsInlineMediaPlayback = YES;
    if ([wcfg respondsToSelector:@selector(setMediaTypesRequiringUserActionForPlayback:)]) {
        wcfg.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    }
    _web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 62, W, H - 122) configuration:wcfg];
    _web.navigationDelegate = self;
    _web.backgroundColor = [UIColor blackColor];
    _web.opaque = NO;
    [self.view addSubview:_web];

    _info = [[UILabel alloc] initWithFrame:CGRectMake(10, H - 56, W - 20, 50)];
    _info.numberOfLines = 2;
    _info.font = [UIFont boldSystemFontOfSize:12.5];
    _info.textColor = [UIColor colorWithRed:0.86 green:0.98 blue:0.90 alpha:1.0];
    _info.text = [NSString stringWithFormat:@"%@\n%@  ·  %@",
                  self.video[@"title"] ?: @"", self.video[@"author"] ?: @"", self.video[@"duration"] ?: @""];
    [self.view addSubview:_info];

    [self loadEmbedPlayer];
}

- (void)closeTapped {
    [_web loadHTMLString:@"" baseURL:nil];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)loadEmbedPlayer {
    NSString *vid = self.video[@"videoId"] ?: @"";
    NSString *embedURL = [NSString stringWithFormat:@"https://www.youtube-nocookie.com/embed/%@?playsinline=1&autoplay=1&rel=0&modestbranding=1", vid];
    NSString *html = [NSString stringWithFormat:
        @"<!doctype html><html><head><meta name='viewport' content='width=device-width,initial-scale=1,maximum-scale=1'>"
        @"<style>html,body{margin:0;padding:0;background:#000;height:100%%;overflow:hidden;}"
        @"iframe{width:100%%;height:100%%;border:0;}</style></head><body>"
        @"<iframe src='%@' allow='autoplay; encrypted-media; fullscreen' allowfullscreen playsinline></iframe>"
        @"</body></html>", embedURL];
    [_web loadHTMLString:html baseURL:[NSURL URLWithString:@"https://www.youtube-nocookie.com/"]];
}

- (void)loadMobileYouTube {
    NSString *vid = self.video[@"videoId"] ?: @"";
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://m.youtube.com/watch?v=%@", vid]];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 14_8 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/14.1.2 Mobile/15E148 Safari/604.1" forHTTPHeaderField:@"User-Agent"];
    [_web loadRequest:req];
}

- (void)tryNativeAVPlayer {
    NSString *vid = self.video[@"videoId"] ?: @"";
    _info.text = @"Получение прямого потока YouTube (AVPlayer)...";
    NSArray<NSDictionary *> *clients = @[
        @{
            @"ua": @"com.google.ios.youtube/20.03.02 (iPhone16,2; U; CPU iOS 18_2_1 like Mac OS X;)",
            @"client": @{ @"clientName": @"IOS", @"clientVersion": @"20.03.02", @"deviceMake": @"Apple", @"deviceModel": @"iPhone16,2", @"osName": @"iPhone", @"osVersion": @"18.2.1.22C161", @"hl": @"ru", @"gl": @"RU", @"visitorData": (self.visitorData ?: @"") }
        },
        @{
            @"ua": @"com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12L) gzip",
            @"client": @{ @"clientName": @"ANDROID_VR", @"clientVersion": @"1.61.48", @"deviceMake": @"Oculus", @"deviceModel": @"Quest 3", @"osName": @"Android", @"osVersion": @"12L", @"androidSdkVersion": @32, @"hl": @"ru", @"gl": @"RU", @"visitorData": (self.visitorData ?: @"") }
        }
    ];
    [self tryNativeClientIndex:0 clients:clients vid:vid];
}

- (void)tryNativeClientIndex:(NSInteger)idx clients:(NSArray<NSDictionary *> *)clients vid:(NSString *)vid {
    if (idx >= (NSInteger)clients.count) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_info.text = @"Прямой поток защищён YouTube — открыт режим Embed / m.YT.";
            self->_modeSeg.selectedSegmentIndex = 1;
            [self loadMobileYouTube];
        });
        return;
    }
    NSDictionary *c = clients[(NSUInteger)idx];
    NSDictionary *body = @{
        @"videoId": vid,
        @"context": @{ @"client": c[@"client"] },
        @"contentCheckOk": @YES,
        @"racyCheckOk": @YES
    };
    NSURL *u = [NSURL URLWithString:@"https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:c[@"ua"] forHTTPHeaderField:@"User-Agent"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];

    NSURLSession *s = [TubeTLS sessionWithTimeout:8.0];
    [[s dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        [s finishTasksAndInvalidate];
        NSString *streamURL = nil;
        if (data.length > 100) {
            NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSDictionary *sd = [j isKindOfClass:[NSDictionary class]] ? j[@"streamingData"] : nil;
            if ([sd isKindOfClass:[NSDictionary class]]) {
                NSString *hls = sd[@"hlsManifestUrl"];
                if ([hls isKindOfClass:[NSString class]] && hls.length > 10) streamURL = hls;
                if (!streamURL) {
                    NSArray *fmts = sd[@"formats"];
                    for (NSDictionary *f in ([fmts isKindOfClass:[NSArray class]] ? fmts : @[])) {
                        NSString *fu = f[@"url"];
                        if ([fu isKindOfClass:[NSString class]] && fu.length > 10) { streamURL = fu; break; }
                    }
                }
            }
        }
        if (streamURL.length) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
                [[AVAudioSession sharedInstance] setActive:YES error:nil];
                AVPlayerViewController *pvc = [AVPlayerViewController new];
                pvc.player = [AVPlayer playerWithURL:[NSURL URLWithString:streamURL]];
                [self presentViewController:pvc animated:YES completion:^{ [pvc.player play]; }];
                self->_info.text = self.video[@"title"] ?: @"YouTube";
            });
        } else {
            [self tryNativeClientIndex:idx + 1 clients:clients vid:vid];
        }
    }] resume];
}

- (void)modeChanged {
    if (_modeSeg.selectedSegmentIndex == 0) [self loadEmbedPlayer];
    else if (_modeSeg.selectedSegmentIndex == 1) [self loadMobileYouTube];
    else [self tryNativeAVPlayer];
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

#pragma mark - Main Direct YouTube Search & Feed View Controller

@interface Tube95VC : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate, WKNavigationDelegate> @end
@implementation Tube95VC {
    UITextField *_search;
    UITableView *_table;
    WKWebView *_webBrowse;
    UILabel *_status;
    NSArray<NSDictionary *> *_videos;
    NSCache<NSString *, UIImage *> *_thumbs;
    NSString *_visitorData;
    NSArray<UIButton *> *_chips;
    BOOL _webMode;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.94 green:0.99 blue:0.96 alpha:1.0];
    _thumbs = [[NSCache alloc] init];
    _thumbs.countLimit = 60;
    _visitorData = @"";
    _webMode = NO;

    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(12, 24, W - 110, 28)];
    hdr.text = @"▶ TUBE '95 · Direct YouTube";
    hdr.font = [UIFont boldSystemFontOfSize:15.5];
    hdr.textColor = [UIColor colorWithRed:0.06 green:0.42 blue:0.22 alpha:1.0];
    [self.view addSubview:hdr];

    UIButton *webBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    webBtn.frame = CGRectMake(W - 94, 24, 84, 28);
    webBtn.backgroundColor = [UIColor whiteColor];
    webBtn.layer.cornerRadius = 8;
    webBtn.layer.borderWidth = 1.2;
    webBtn.layer.borderColor = [UIColor colorWithRed:0.14 green:0.68 blue:0.38 alpha:1.0].CGColor;
    [webBtn setTitle:@"🌐 Web YT" forState:UIControlStateNormal];
    [webBtn setTitleColor:[UIColor colorWithRed:0.07 green:0.44 blue:0.24 alpha:1.0] forState:UIControlStateNormal];
    webBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [webBtn addTarget:self action:@selector(toggleWebMode:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:webBtn];

    _search = [[UITextField alloc] initWithFrame:CGRectMake(10, 58, W - 82, 34)];
    _search.backgroundColor = [UIColor whiteColor];
    _search.layer.cornerRadius = 9;
    _search.layer.borderWidth = 1.2;
    _search.layer.borderColor = [UIColor colorWithRed:0.46 green:0.82 blue:0.62 alpha:1.0].CGColor;
    _search.placeholder = @" Поиск прямо в YouTube...";
    _search.font = [UIFont systemFontOfSize:13.5];
    _search.returnKeyType = UIReturnKeySearch;
    _search.clearButtonMode = UITextFieldViewModeWhileEditing;
    _search.delegate = self;
    _search.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 34)];
    _search.leftViewMode = UITextFieldViewModeAlways;
    [self.view addSubview:_search];

    UIButton *go = [UIButton buttonWithType:UIButtonTypeSystem];
    go.frame = CGRectMake(W - 66, 58, 56, 34);
    go.backgroundColor = [UIColor colorWithRed:0.14 green:0.68 blue:0.38 alpha:1.0];
    go.layer.cornerRadius = 9;
    [go setTitle:@"НАЙТИ" forState:UIControlStateNormal];
    [go setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    go.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [go addTarget:self action:@selector(doSearch) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:go];

    NSArray<NSString *> *topics = @[ @"Тренды", @"Музыка", @"Игры", @"iPhone", @"Фильмы" ];
    CGFloat cx = 10;
    CGFloat cw = (W - 20 - 16) / 5.0;
    for (NSUInteger i = 0; i < topics.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(cx + i * (cw + 4), 97, cw, 24);
        b.backgroundColor = [UIColor whiteColor];
        b.layer.cornerRadius = 7;
        b.layer.borderWidth = 1.0;
        b.layer.borderColor = [UIColor colorWithRed:0.62 green:0.88 blue:0.72 alpha:1.0].CGColor;
        [b setTitle:topics[i] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor colorWithRed:0.08 green:0.44 blue:0.24 alpha:1.0] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:10];
        b.tag = (NSInteger)i;
        [b addTarget:self action:@selector(topicTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:b];
    }

    _status = [[UILabel alloc] initWithFrame:CGRectMake(12, 125, W - 24, 18)];
    _status.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    _status.textColor = [UIColor colorWithRed:0.18 green:0.50 blue:0.32 alpha:1.0];
    [self.view addSubview:_status];

    _table = [[UITableView alloc] initWithFrame:CGRectMake(0, 146, W, H - 146) style:UITableViewStylePlain];
    _table.backgroundColor = [UIColor clearColor];
    _table.dataSource = self;
    _table.delegate = self;
    _table.rowHeight = 76;
    _table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:_table];

    WKWebViewConfiguration *wcfg = [[WKWebViewConfiguration alloc] init];
    wcfg.allowsInlineMediaPlayback = YES;
    _webBrowse = [[WKWebView alloc] initWithFrame:CGRectMake(0, 96, W, H - 96) configuration:wcfg];
    _webBrowse.navigationDelegate = self;
    _webBrowse.hidden = YES;
    [self.view addSubview:_webBrowse];

    [self searchYouTubeQuery:@"популярные видео 2025"];
}

- (void)toggleWebMode:(UIButton *)btn {
    _webMode = !_webMode;
    _webBrowse.hidden = !_webMode;
    _table.hidden = _webMode;
    [btn setTitle:(_webMode ? @"📋 Список" : @"🌐 Web YT") forState:UIControlStateNormal];
    if (_webMode && !_webBrowse.URL) {
        NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://m.youtube.com/"]];
        [r setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 14_8 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/14.1.2 Mobile/15E148 Safari/604.1" forHTTPHeaderField:@"User-Agent"];
        [_webBrowse loadRequest:r];
    }
}

- (void)topicTapped:(UIButton *)btn {
    NSArray<NSString *> *qs = @[ @"популярные видео youtube", @"музыка хиты клипы", @"прохождение игр youtube", @"iphone 5s ios 10 обзор", @"лучшие трейлеры фильмов" ];
    NSString *q = qs[(NSUInteger)btn.tag % qs.count];
    _search.text = btn.currentTitle;
    if (_webMode) {
        NSString *enc = [q stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
        [_webBrowse loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"https://m.youtube.com/results?search_query=%@", enc]]]];
    } else {
        [self searchYouTubeQuery:q];
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf { [tf resignFirstResponder]; [self doSearch]; return YES; }

- (void)doSearch {
    [_search resignFirstResponder];
    NSString *q = [_search.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!q.length) return;
    if (_webMode) {
        NSString *enc = [q stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
        [_webBrowse loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"https://m.youtube.com/results?search_query=%@", enc]]]];
    } else {
        [self searchYouTubeQuery:q];
    }
}

- (void)searchYouTubeQuery:(NSString *)query {
    _status.text = [NSString stringWithFormat:@"Поиск на серверах YouTube: %@...", query];
    NSArray<NSString *> *hosts = @[ @"youtubei.googleapis.com", @"www.youtube.com" ];
    [self tryInnertubeSearchQuery:query hosts:hosts index:0];
}

- (void)tryInnertubeSearchQuery:(NSString *)query hosts:(NSArray<NSString *> *)hosts index:(NSInteger)idx {
    if (idx >= (NSInteger)hosts.count) {
        [self tryPipedFallbackQuery:query];
        return;
    }
    NSString *host = hosts[(NSUInteger)idx];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://%@/youtubei/v1/search?prettyPrint=false", host]];
    NSDictionary *body = @{
        @"context": @{
            @"client": @{
                @"clientName": @"WEB",
                @"clientVersion": @"2.20250201.00.00",
                @"hl": @"ru",
                @"gl": @"RU"
            }
        },
        @"query": query
    };
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15" forHTTPHeaderField:@"User-Agent"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];

    NSURLSession *s = [TubeTLS sessionWithTimeout:7.0];
    [[s dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        [s finishTasksAndInvalidate];
        if (!err && data.length > 200) {
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([json isKindOfClass:[NSDictionary class]]) {
                NSString *vd = json[@"responseContext"][@"visitorData"];
                if ([vd isKindOfClass:[NSString class]] && vd.length) self->_visitorData = vd;
                NSMutableArray<NSDictionary *> *vids = [NSMutableArray array];
                NSMutableSet<NSString *> *seen = [NSMutableSet set];
                YTWalkVideos(json, vids, seen);
                if (vids.count > 0) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        self->_videos = vids;
                        self->_status.text = [NSString stringWithFormat:@"YouTube (%@): найдено %lu видео", host, (unsigned long)vids.count];
                        [self->_table reloadData];
                    });
                    return;
                }
            }
        }
        [self tryInnertubeSearchQuery:query hosts:hosts index:idx + 1];
    }] resume];
}

- (void)tryPipedFallbackQuery:(NSString *)query {
    NSString *enc = [query stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://api.piped.private.coffee/search?q=%@&filter=videos", enc]];
    NSURLSession *s = [TubeTLS sessionWithTimeout:8.0];
    [[s dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        [s finishTasksAndInvalidate];
        NSMutableArray<NSDictionary *> *vids = [NSMutableArray array];
        if (!err && data.length > 60) {
            NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSArray *items = [j isKindOfClass:[NSDictionary class]] ? j[@"items"] : nil;
            for (NSDictionary *it in ([items isKindOfClass:[NSArray class]] ? items : @[])) {
                NSString *wu = it[@"url"];
                if (![wu isKindOfClass:[NSString class]]) continue;
                NSRange r = [wu rangeOfString:@"v="];
                if (r.location == NSNotFound) continue;
                NSString *vid = [wu substringFromIndex:r.location + 2];
                NSString *title = it[@"title"] ?: @"Video";
                NSString *author = it[@"uploaderName"] ?: @"YouTube";
                NSInteger sec = [it[@"duration"] integerValue];
                NSString *dur = sec > 0 ? [NSString stringWithFormat:@"%ld:%02ld", (long)(sec/60), (long)(sec%60)] : @"";
                [vids addObject:@{
                    @"videoId": vid, @"title": title, @"author": author, @"duration": dur, @"views": @"",
                    @"thumb": [NSString stringWithFormat:@"https://i.ytimg.com/vi/%@/mqdefault.jpg", vid]
                }];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (vids.count > 0) {
                self->_videos = vids;
                self->_status.text = [NSString stringWithFormat:@"YouTube Mirror: найдено %lu видео", (unsigned long)vids.count];
                [self->_table reloadData];
            } else {
                self->_status.text = @"Сеть ограничила API — нажмите «🌐 Web YT» для прямого YouTube.";
            }
        });
    }] resume];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_videos.count; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"v"];
    if (!c) {
        c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"v"];
        c.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.90];
        c.textLabel.font = [UIFont boldSystemFontOfSize:12.5];
        c.textLabel.numberOfLines = 2;
        c.textLabel.textColor = [UIColor colorWithRed:0.06 green:0.24 blue:0.14 alpha:1.0];
        c.detailTextLabel.font = [UIFont systemFontOfSize:11];
        c.detailTextLabel.textColor = [UIColor colorWithRed:0.22 green:0.50 blue:0.34 alpha:1.0];
        c.imageView.contentMode = UIViewContentModeScaleAspectFill;
        c.imageView.clipsToBounds = YES;
        c.imageView.layer.cornerRadius = 6;
    }
    NSDictionary *v = _videos[(NSUInteger)ip.row];
    NSString *vid = v[@"videoId"] ?: @"";
    c.textLabel.text = v[@"title"] ?: @"Video";
    NSString *dur = v[@"duration"];
    NSString *views = v[@"views"];
    c.detailTextLabel.text = [NSString stringWithFormat:@"%@%@%@",
                              v[@"author"] ?: @"YouTube",
                              dur.length ? [NSString stringWithFormat:@"  ·  %@", dur] : @"",
                              views.length ? [NSString stringWithFormat:@"  ·  %@", views] : @""];

    UIImage *cached = [_thumbs objectForKey:vid];
    if (cached) {
        c.imageView.image = cached;
    } else {
        // Placeholder thumbnail
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(88, 52), YES, 1.0);
        [[UIColor colorWithRed:0.84 green:0.95 blue:0.88 alpha:1.0] setFill];
        UIRectFill(CGRectMake(0, 0, 88, 52));
        UIImage *ph = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        c.imageView.image = ph;

        NSString *turl = v[@"thumb"];
        if (turl.length) {
            NSURLSession *s = [TubeTLS sessionWithTimeout:8.0];
            [[s dataTaskWithURL:[NSURL URLWithString:turl] completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
                [s finishTasksAndInvalidate];
                if (d.length > 200) {
                    UIImage *img = [UIImage imageWithData:d];
                    if (img) {
                        UIGraphicsBeginImageContextWithOptions(CGSizeMake(88, 52), YES, 2.0);
                        [img drawInRect:CGRectMake(0, 0, 88, 52)];
                        UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext();
                        UIGraphicsEndImageContext();
                        if (scaled) {
                            [self->_thumbs setObject:scaled forKey:vid];
                            dispatch_async(dispatch_get_main_queue(), ^{
                                UITableViewCell *cell = [self->_table cellForRowAtIndexPath:ip];
                                if (cell) { cell.imageView.image = scaled; [cell setNeedsLayout]; }
                            });
                        }
                    }
                }
            }] resume];
        }
    }
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *v = _videos[(NSUInteger)ip.row];
    TubePlayerVC *pvc = [[TubePlayerVC alloc] init];
    pvc.video = v;
    pvc.visitorData = _visitorData;
    [self presentViewController:pvc animated:YES completion:nil];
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
    self.window.rootViewController = [Tube95VC new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class])); } }
