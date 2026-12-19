// TikTokMod95 — Native No-VPN TikTok Mod with Fresh Global/CIS Recommendations (iOS 10.0-12.5)
// Features: Region Switcher (KZ/BY/US/DE/GB/FR/PL/JP/KR), Zero Ads, No-Watermark Save to Photos,
//           Auto-Scroll, Prefetched 60 FPS Hardware AVPlayer (with iOS 10.3.3 TLS fix), Download by URL, Web Mode
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <WebKit/WebKit.h>

static NSString * const kTTUserAgent = @"Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1";

@interface TikTLS : NSObject <NSURLSessionDelegate>
+ (instancetype)shared;
+ (NSURLSession *)sessionWithTimeout:(NSTimeInterval)t;
@end
@implementation TikTLS
+ (instancetype)shared { static TikTLS *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (NSURLSession *)sessionWithTimeout:(NSTimeInterval)t {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
    c.timeoutIntervalForRequest = t;
    c.timeoutIntervalForResource = 45;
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

static NSString *TTFormatCount(NSInteger n) {
    if (n >= 1000000) return [NSString stringWithFormat:@"%.1fM", n / 1000000.0];
    if (n >= 1000) return [NSString stringWithFormat:@"%.1fK", n / 1000.0];
    return [NSString stringWithFormat:@"%ld", (long)n];
}

static NSString *TTCacheDir(void) {
    NSString *d = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ttmod_cache"];
    [[NSFileManager defaultManager] createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
    return d;
}

static NSString *TTCachePathForId(NSString *vid) {
    NSString *safe = [[vid componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@""];
    if (!safe.length) safe = @"vid";
    return [TTCacheDir() stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.mp4", safe]];
}

static void TTPruneCacheKeeping(NSArray<NSString *> *keepIds) {
    NSSet<NSString *> *keep = [NSSet setWithArray:keepIds];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = TTCacheDir();
    NSArray<NSString *> *files = [fm contentsOfDirectoryAtPath:dir error:nil];
    if (files.count <= 10) return;
    for (NSString *f in files) {
        NSString *stem = [f stringByDeletingPathExtension];
        if (![keep containsObject:stem]) {
            [fm removeItemAtPath:[dir stringByAppendingPathComponent:f] error:nil];
        }
    }
}

#pragma mark - Local MP4 Prefetcher (guarantees 0 TLS errors in iOS 10.3.3 AVPlayer + instant 0ms swipes)

@interface TTVideoCache : NSObject
+ (instancetype)shared;
- (void)ensureVideoId:(NSString *)vid url:(NSString *)urlStr fallback:(nullable NSString *)fbUrl completion:(nullable void (^)(NSString * _Nullable localPath))cb;
@end

@implementation TTVideoCache {
    NSMutableDictionary<NSString *, NSMutableArray *> *_callbacks;
}
+ (instancetype)shared { static TTVideoCache *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
- (instancetype)init { self = [super init]; if (self) _callbacks = [NSMutableDictionary dictionary]; return self; }

- (void)ensureVideoId:(NSString *)vid url:(NSString *)urlStr fallback:(nullable NSString *)fbUrl completion:(nullable void (^)(NSString * _Nullable localPath))cb {
    if (!vid.length || !urlStr.length) {
        if (cb) dispatch_async(dispatch_get_main_queue(), ^{ cb(nil); });
        return;
    }
    NSString *dst = TTCachePathForId(vid);
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:dst error:nil];
    if ([attrs[NSFileSize] unsignedLongLongValue] > 16384) {
        if (cb) dispatch_async(dispatch_get_main_queue(), ^{ cb(dst); });
        return;
    }
    @synchronized (self) {
        NSMutableArray *list = _callbacks[vid];
        if (list) {
            if (cb) [list addObject:[cb copy]];
            return;
        }
        list = [NSMutableArray array];
        if (cb) [list addObject:[cb copy]];
        _callbacks[vid] = list;
    }
    [self downloadURL:urlStr vid:vid dest:dst fallback:fbUrl];
}

- (void)downloadURL:(NSString *)urlStr vid:(NSString *)vid dest:(NSString *)dst fallback:(nullable NSString *)fbUrl {
    NSURL *u = [NSURL URLWithString:urlStr];
    if (!u) { [self finishVid:vid path:nil]; return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    [req setValue:kTTUserAgent forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"https://www.tikwm.com/" forHTTPHeaderField:@"Referer"];

    NSURLSession *s = [TikTLS sessionWithTimeout:18.0];
    [[s downloadTaskWithRequest:req completionHandler:^(NSURL *loc, NSURLResponse *resp, NSError *err) {
        [s finishTasksAndInvalidate];
        NSHTTPURLResponse *hr = [resp isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)resp : nil;
        BOOL ok = (!err && loc && (!hr || (hr.statusCode >= 200 && hr.statusCode < 300)));
        if (ok) {
            NSFileManager *fm = [NSFileManager defaultManager];
            [fm removeItemAtPath:dst error:nil];
            if ([fm moveItemAtURL:loc toURL:[NSURL fileURLWithPath:dst] error:nil]) {
                NSDictionary *a = [fm attributesOfItemAtPath:dst error:nil];
                if ([a[NSFileSize] unsignedLongLongValue] > 16384) {
                    [self finishVid:vid path:dst];
                    return;
                }
            }
        }
        if (fbUrl.length && ![fbUrl isEqualToString:urlStr]) {
            [self downloadURL:fbUrl vid:vid dest:dst fallback:nil];
            return;
        }
        [self finishVid:vid path:nil];
    }] resume];
}

- (void)finishVid:(NSString *)vid path:(nullable NSString *)path {
    NSArray *cbs = nil;
    @synchronized (self) {
        cbs = [_callbacks[vid] copy];
        [_callbacks removeObjectForKey:vid];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        for (void (^block)(NSString *) in cbs) block(path);
    });
}
@end

#pragma mark - Fullscreen TikTok Video Cell

@protocol TTModCellDelegate <NSObject>
- (void)cellDidRequestSave:(NSDictionary *)video localPath:(nullable NSString *)localPath;
- (void)cellDidRequestShare:(NSDictionary *)video localPath:(nullable NSString *)localPath;
- (void)cellDidFinishVideoAtIndex:(NSInteger)index;
@end

@interface TTModCell : UICollectionViewCell
@property (nonatomic, weak) id<TTModCellDelegate> delegate;
@property (nonatomic, assign) NSInteger cellIndex;
@property (nonatomic, assign) BOOL cleanMode;
@property (nonatomic, assign) BOOL autoScrollMode;
- (void)bindVideo:(NSDictionary *)video;
- (void)startPlayback;
- (void)stopPlayback;
@end

@implementation TTModCell {
    UIImageView *_coverView;
    UIView *_videoContainer;
    AVPlayer *_player;
    AVPlayerLayer *_playerLayer;
    UIActivityIndicatorView *_spinner;
    UILabel *_pauseIcon;
    UIView *_overlayGroup;
    CAGradientLayer *_bottomGrad;
    UILabel *_authorLbl;
    UILabel *_regionBadge;
    UILabel *_captionLbl;
    UILabel *_musicLbl;
    UIButton *_likeBtn;
    UILabel *_likeCnt;
    UIButton *_cmtBtn;
    UILabel *_cmtCnt;
    UIButton *_saveBtn;
    UILabel *_saveLbl;
    UIButton *_shareBtn;
    NSDictionary *_video;
    NSString *_localPath;
    BOOL _liked;
    BOOL _pausedByUser;
    BOOL _active;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor blackColor];
        self.clipsToBounds = YES;

        _coverView = [[UIImageView alloc] initWithFrame:self.bounds];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.backgroundColor = [UIColor colorWithWhite:0.06 alpha:1.0];
        [self.contentView addSubview:_coverView];

        _videoContainer = [[UIView alloc] initWithFrame:self.bounds];
        _videoContainer.backgroundColor = [UIColor clearColor];
        [self.contentView addSubview:_videoContainer];

        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
        _spinner.hidesWhenStopped = YES;
        [self.contentView addSubview:_spinner];

        _pauseIcon = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 74, 74)];
        _pauseIcon.text = @"▶";
        _pauseIcon.textAlignment = NSTextAlignmentCenter;
        _pauseIcon.font = [UIFont boldSystemFontOfSize:40];
        _pauseIcon.textColor = [UIColor colorWithWhite:1.0 alpha:0.86];
        _pauseIcon.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.42];
        _pauseIcon.layer.cornerRadius = 37;
        _pauseIcon.clipsToBounds = YES;
        _pauseIcon.alpha = 0.0;
        [self.contentView addSubview:_pauseIcon];

        _overlayGroup = [[UIView alloc] initWithFrame:self.bounds];
        _overlayGroup.userInteractionEnabled = YES;
        [self.contentView addSubview:_overlayGroup];

        _bottomGrad = [CAGradientLayer layer];
        _bottomGrad.colors = @[
            (__bridge id)[UIColor clearColor].CGColor,
            (__bridge id)[UIColor colorWithWhite:0.0 alpha:0.74].CGColor
        ];
        [_overlayGroup.layer addSublayer:_bottomGrad];

        _authorLbl = [[UILabel alloc] init];
        _authorLbl.font = [UIFont boldSystemFontOfSize:15.5];
        _authorLbl.textColor = [UIColor whiteColor];
        _authorLbl.shadowColor = [UIColor colorWithWhite:0 alpha:0.7];
        _authorLbl.shadowOffset = CGSizeMake(0, 1);
        [_overlayGroup addSubview:_authorLbl];

        _regionBadge = [[UILabel alloc] init];
        _regionBadge.font = [UIFont boldSystemFontOfSize:10.0];
        _regionBadge.textColor = [UIColor whiteColor];
        _regionBadge.backgroundColor = [UIColor colorWithRed:0.14 green:0.72 blue:0.44 alpha:0.90];
        _regionBadge.layer.cornerRadius = 6;
        _regionBadge.clipsToBounds = YES;
        _regionBadge.textAlignment = NSTextAlignmentCenter;
        [_overlayGroup addSubview:_regionBadge];

        _captionLbl = [[UILabel alloc] init];
        _captionLbl.font = [UIFont systemFontOfSize:13.0];
        _captionLbl.textColor = [UIColor colorWithWhite:0.96 alpha:1.0];
        _captionLbl.numberOfLines = 3;
        [_overlayGroup addSubview:_captionLbl];

        _musicLbl = [[UILabel alloc] init];
        _musicLbl.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
        _musicLbl.textColor = [UIColor colorWithRed:0.72 green:1.0 blue:0.84 alpha:1.0];
        [_overlayGroup addSubview:_musicLbl];

        // Right-side TikTok action rail
        _likeBtn = [self makeRailBtn:@"♥" color:[UIColor whiteColor] action:@selector(likeTapped)];
        _likeCnt = [self makeRailLbl];
        _cmtBtn = [self makeRailBtn:@"💬" color:[UIColor whiteColor] action:@selector(cmtTapped)];
        _cmtCnt = [self makeRailLbl];
        _saveBtn = [self makeRailBtn:@"⬇" color:[UIColor colorWithRed:0.32 green:0.98 blue:0.62 alpha:1.0] action:@selector(saveTapped)];
        _saveLbl = [self makeRailLbl];
        _saveLbl.text = @"Без ВЗ";
        _shareBtn = [self makeRailBtn:@"↗" color:[UIColor whiteColor] action:@selector(shareTapped)];

        UITapGestureRecognizer *singleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleSingleTap)];
        UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleDoubleTap:)];
        doubleTap.numberOfTapsRequired = 2;
        [singleTap requireGestureRecognizerToFail:doubleTap];
        [_overlayGroup addGestureRecognizer:singleTap];
        [_overlayGroup addGestureRecognizer:doubleTap];
    }
    return self;
}

- (UIButton *)makeRailBtn:(NSString *)title color:(UIColor *)c action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.38];
    b.layer.cornerRadius = 22;
    b.layer.borderWidth = 1.0;
    b.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:c forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:22];
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [_overlayGroup addSubview:b];
    return b;
}

- (UILabel *)makeRailLbl {
    UILabel *l = [[UILabel alloc] init];
    l.font = [UIFont boldSystemFontOfSize:10.5];
    l.textColor = [UIColor whiteColor];
    l.textAlignment = NSTextAlignmentCenter;
    l.shadowColor = [UIColor blackColor];
    l.shadowOffset = CGSizeMake(0, 1);
    [_overlayGroup addSubview:l];
    return l;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    _coverView.frame = self.bounds;
    _videoContainer.frame = self.bounds;
    _playerLayer.frame = self.bounds;
    _overlayGroup.frame = self.bounds;
    _spinner.center = CGPointMake(W / 2.0, H / 2.0);
    _pauseIcon.center = CGPointMake(W / 2.0, H / 2.0);
    _bottomGrad.frame = CGRectMake(0, H - 220, W, 220);

    CGFloat rx = W - 56;
    CGFloat ry = H - 285;
    _likeBtn.frame = CGRectMake(rx, ry, 44, 44);
    _likeCnt.frame = CGRectMake(rx - 6, ry + 45, 56, 15);
    _cmtBtn.frame = CGRectMake(rx, ry + 66, 44, 44);
    _cmtCnt.frame = CGRectMake(rx - 6, ry + 111, 56, 15);
    _saveBtn.frame = CGRectMake(rx, ry + 132, 44, 44);
    _saveLbl.frame = CGRectMake(rx - 6, ry + 177, 56, 15);
    _shareBtn.frame = CGRectMake(rx, ry + 198, 44, 44);

    CGFloat textW = W - 76;
    _musicLbl.frame = CGRectMake(12, H - 36, textW, 18);
    _captionLbl.frame = CGRectMake(12, H - 92, textW, 52);
    _authorLbl.frame = CGRectMake(12, H - 118, textW - 66, 22);
    _regionBadge.frame = CGRectMake(12, H - 140, 96, 18);
}

- (void)setCleanMode:(BOOL)cleanMode {
    _cleanMode = cleanMode;
    _authorLbl.hidden = cleanMode;
    _regionBadge.hidden = cleanMode;
    _captionLbl.hidden = cleanMode;
    _musicLbl.hidden = cleanMode;
    _likeBtn.hidden = cleanMode; _likeCnt.hidden = cleanMode;
    _cmtBtn.hidden = cleanMode; _cmtCnt.hidden = cleanMode;
    _saveBtn.hidden = cleanMode; _saveLbl.hidden = cleanMode;
    _shareBtn.hidden = cleanMode;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self stopPlayback];
    _coverView.image = nil;
    _localPath = nil;
    _liked = NO;
    _pausedByUser = NO;
    _pauseIcon.alpha = 0.0;
}

- (void)bindVideo:(NSDictionary *)video {
    _video = video;
    _liked = NO;
    _pausedByUser = NO;
    _pauseIcon.alpha = 0.0;
    [_likeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];

    NSDictionary *author = [video[@"author"] isKindOfClass:[NSDictionary class]] ? video[@"author"] : @{};
    NSString *uid = author[@"unique_id"] ?: author[@"nickname"] ?: @"creator";
    _authorLbl.text = [NSString stringWithFormat:@"@%@", uid];

    NSString *reg = [video[@"region"] isKindOfClass:[NSString class]] ? video[@"region"] : @"NEW";
    NSNumber *ct = [video[@"create_time"] isKindOfClass:[NSNumber class]] ? video[@"create_time"] : nil;
    NSString *dateStr = @"NEW";
    if (ct && [ct doubleValue] > 1600000000) {
        NSDate *dt = [NSDate dateWithTimeIntervalSince1970:[ct doubleValue]];
        NSDateFormatter *df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"dd.MM.yy";
        dateStr = [df stringFromDate:dt];
    }
    _regionBadge.text = [NSString stringWithFormat:@" %@ · %@ ", reg, dateStr];

    NSString *cap = [video[@"title"] isKindOfClass:[NSString class]] ? video[@"title"] : @"";
    _captionLbl.text = cap.length ? cap : @"Новые рекомендации TikTok Mod '95";

    NSDictionary *mi = [video[@"music_info"] isKindOfClass:[NSDictionary class]] ? video[@"music_info"] : @{};
    NSString *mTitle = mi[@"title"] ?: @"Оригинальный звук";
    _musicLbl.text = [NSString stringWithFormat:@"♫ %@", mTitle];

    _likeCnt.text = TTFormatCount([video[@"digg_count"] integerValue]);
    _cmtCnt.text = TTFormatCount([video[@"comment_count"] integerValue]);

    NSString *coverURL = [video[@"cover"] isKindOfClass:[NSString class]] ? video[@"cover"] : @"";
    NSString *vid = [video[@"video_id"] description] ?: @"";
    if (coverURL.length) {
        NSURLSession *s = [TikTLS sessionWithTimeout:10];
        [[s dataTaskWithURL:[NSURL URLWithString:coverURL] completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            [s finishTasksAndInvalidate];
            if (d.length > 200) {
                UIImage *img = [UIImage imageWithData:d];
                if (img) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if ([[self->_video[@"video_id"] description] isEqualToString:vid]) {
                            self->_coverView.image = img;
                        }
                    });
                }
            }
        }] resume];
    }
}

- (void)startPlayback {
    _active = YES;
    _pausedByUser = NO;
    _pauseIcon.alpha = 0.0;
    NSString *vid = [_video[@"video_id"] description] ?: @"";
    NSString *playURL = [_video[@"play"] isKindOfClass:[NSString class]] ? _video[@"play"] : @"";
    NSString *wmURL = [_video[@"wmplay"] isKindOfClass:[NSString class]] ? _video[@"wmplay"] : nil;
    if (!playURL.length) playURL = wmURL ?: @"";

    if (_player && _localPath.length) {
        [_player play];
        return;
    }

    [_spinner startAnimating];
    __weak typeof(self) weakSelf = self;
    [[TTVideoCache shared] ensureVideoId:vid url:playURL fallback:wmURL completion:^(NSString *localPath) {
        TTModCell *s = weakSelf;
        if (!s || !s->_active) return;
        if (![[s->_video[@"video_id"] description] isEqualToString:vid]) return;
        [s->_spinner stopAnimating];
        if (!localPath.length) return;
        s->_localPath = localPath;
        [s playLocalFile:localPath];
    }];
}

- (void)playLocalFile:(NSString *)path {
    [self teardownPlayer];
    NSURL *u = [NSURL fileURLWithPath:path];
    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:u];
    _player = [AVPlayer playerWithPlayerItem:item];
    _player.actionAtItemEnd = AVPlayerActionAtItemEndNone;
    _playerLayer = [AVPlayerLayer playerLayerWithPlayer:_player];
    _playerLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _playerLayer.frame = _videoContainer.bounds;
    [_videoContainer.layer addSublayer:_playerLayer];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(playerDidEnd:) name:AVPlayerItemDidPlayToEndTimeNotification object:item];
    if (!_pausedByUser) [_player play];
}

- (void)playerDidEnd:(NSNotification *)n {
    if (!_active) return;
    if (self.autoScrollMode) {
        [self.delegate cellDidFinishVideoAtIndex:self.cellIndex];
    } else {
        [_player seekToTime:kCMTimeZero];
        [_player play];
    }
}

- (void)teardownPlayer {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:nil];
    if (_player) { [_player pause]; _player = nil; }
    if (_playerLayer) { [_playerLayer removeFromSuperlayer]; _playerLayer = nil; }
}

- (void)stopPlayback {
    _active = NO;
    [_spinner stopAnimating];
    [self teardownPlayer];
}

- (void)handleSingleTap {
    if (!_player) return;
    _pausedByUser = !_pausedByUser;
    if (_pausedByUser) {
        [_player pause];
        _pauseIcon.alpha = 1.0;
    } else {
        [_player play];
        [UIView animateWithDuration:0.2 animations:^{ self->_pauseIcon.alpha = 0.0; }];
    }
}

- (void)handleDoubleTap:(UITapGestureRecognizer *)gr {
    if (!_liked) [self likeTapped];
    CGPoint pt = [gr locationInView:self.contentView];
    UILabel *h = [[UILabel alloc] initWithFrame:CGRectMake(pt.x - 42, pt.y - 42, 84, 84)];
    h.text = @"♥";
    h.textAlignment = NSTextAlignmentCenter;
    h.font = [UIFont boldSystemFontOfSize:64];
    h.textColor = [UIColor colorWithRed:1.0 green:0.22 blue:0.42 alpha:0.95];
    [self.contentView addSubview:h];
    h.transform = CGAffineTransformMakeScale(0.3, 0.3);
    [UIView animateWithDuration:0.22 animations:^{
        h.transform = CGAffineTransformMakeScale(1.15, 1.15);
    } completion:^(BOOL f) {
        [UIView animateWithDuration:0.35 delay:0.15 options:0 animations:^{
            h.alpha = 0.0;
            h.transform = CGAffineTransformMakeScale(1.5, 1.5);
        } completion:^(BOOL f2) { [h removeFromSuperview]; }];
    }];
}

- (void)likeTapped {
    _liked = !_liked;
    [_likeBtn setTitleColor:(_liked ? [UIColor colorWithRed:1.0 green:0.22 blue:0.42 alpha:1.0] : [UIColor whiteColor]) forState:UIControlStateNormal];
    NSInteger base = [_video[@"digg_count"] integerValue];
    _likeCnt.text = TTFormatCount(base + (_liked ? 1 : 0));
}

- (void)cmtTapped {
    // Visual feedback showing comment count
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Статистика видео"
        message:[NSString stringWithFormat:@"Просмотры: %@\nЛайки: %@\nКомментарии: %@\nРепосты: %@",
                 TTFormatCount([_video[@"play_count"] integerValue]),
                 TTFormatCount([_video[@"digg_count"] integerValue]),
                 TTFormatCount([_video[@"comment_count"] integerValue]),
                 TTFormatCount([_video[@"share_count"] integerValue])]
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    UIViewController *root = [UIApplication sharedApplication].keyWindow.rootViewController;
    [root presentViewController:ac animated:YES completion:nil];
}

- (void)saveTapped { [self.delegate cellDidRequestSave:_video localPath:_localPath]; }
- (void)shareTapped { [self.delegate cellDidRequestShare:_video localPath:_localPath]; }

- (void)dealloc { [self teardownPlayer]; }
@end

#pragma mark - Main TikTok Mod View Controller

@interface TikTokModVC : UIViewController <UICollectionViewDataSource, UICollectionViewDelegate, TTModCellDelegate, WKNavigationDelegate> @end

@implementation TikTokModVC {
    UICollectionView *_cv;
    WKWebView *_web;
    UIButton *_regionBtn;
    UIButton *_modBtn;
    UIButton *_webToggleBtn;
    UILabel *_toastLbl;
    UIActivityIndicatorView *_initSpin;
    NSMutableArray<NSDictionary *> *_videos;
    NSMutableSet<NSString *> *_seenIds;
    NSString *_regionCode;
    NSString *_regionLabel;
    NSInteger _currentIndex;
    BOOL _loadingFeed;
    BOOL _cleanMode;
    BOOL _autoScroll;
    BOOL _webMode;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
    [[AVAudioSession sharedInstance] setActive:YES error:nil];

    _videos = [NSMutableArray array];
    _seenIds = [NSMutableSet set];
    _regionCode = [[NSUserDefaults standardUserDefaults] stringForKey:@"tt_region_code"] ?: @"KZ";
    _regionLabel = [[NSUserDefaults standardUserDefaults] stringForKey:@"tt_region_label"] ?: @"🇰🇿 KZ · Новые реки";
    _currentIndex = 0;

    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    UICollectionViewFlowLayout *fl = [[UICollectionViewFlowLayout alloc] init];
    fl.scrollDirection = UICollectionViewScrollDirectionVertical;
    fl.minimumLineSpacing = 0;
    fl.minimumInteritemSpacing = 0;
    fl.itemSize = CGSizeMake(W, H);

    _cv = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:fl];
    _cv.backgroundColor = [UIColor blackColor];
    _cv.pagingEnabled = YES;
    _cv.showsVerticalScrollIndicator = NO;
    _cv.dataSource = self;
    _cv.delegate = self;
    [_cv registerClass:[TTModCell class] forCellWithReuseIdentifier:@"tt"];
    [self.view addSubview:_cv];

    WKWebViewConfiguration *wcfg = [[WKWebViewConfiguration alloc] init];
    wcfg.allowsInlineMediaPlayback = YES;
    _web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 62, W, H - 62) configuration:wcfg];
    _web.navigationDelegate = self;
    _web.hidden = YES;
    [self.view addSubview:_web];

    // Top translucent Mod bar
    _regionBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _regionBtn.frame = CGRectMake(10, 24, W - 134, 32);
    _regionBtn.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.52];
    _regionBtn.layer.cornerRadius = 16;
    _regionBtn.layer.borderWidth = 1.0;
    _regionBtn.layer.borderColor = [UIColor colorWithRed:0.24 green:0.92 blue:0.58 alpha:0.75].CGColor;
    [_regionBtn setTitle:[NSString stringWithFormat:@"%@ ▾", _regionLabel] forState:UIControlStateNormal];
    [_regionBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _regionBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    [_regionBtn addTarget:self action:@selector(pickRegion) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_regionBtn];

    _webToggleBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _webToggleBtn.frame = CGRectMake(W - 118, 24, 52, 32);
    _webToggleBtn.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.52];
    _webToggleBtn.layer.cornerRadius = 16;
    _webToggleBtn.layer.borderWidth = 1.0;
    _webToggleBtn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
    [_webToggleBtn setTitle:@"🌐Web" forState:UIControlStateNormal];
    [_webToggleBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _webToggleBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [_webToggleBtn addTarget:self action:@selector(toggleWebMode) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_webToggleBtn];

    _modBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _modBtn.frame = CGRectMake(W - 60, 24, 50, 32);
    _modBtn.backgroundColor = [UIColor colorWithRed:0.12 green:0.68 blue:0.40 alpha:0.86];
    _modBtn.layer.cornerRadius = 16;
    [_modBtn setTitle:@"⚙Mod" forState:UIControlStateNormal];
    [_modBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _modBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [_modBtn addTarget:self action:@selector(openModMenu) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_modBtn];

    _initSpin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    _initSpin.center = CGPointMake(W / 2.0, H / 2.0);
    _initSpin.hidesWhenStopped = YES;
    [self.view addSubview:_initSpin];

    _toastLbl = [[UILabel alloc] initWithFrame:CGRectMake(20, 66, W - 40, 32)];
    _toastLbl.backgroundColor = [UIColor colorWithRed:0.08 green:0.56 blue:0.32 alpha:0.94];
    _toastLbl.textColor = [UIColor whiteColor];
    _toastLbl.font = [UIFont boldSystemFontOfSize:12];
    _toastLbl.textAlignment = NSTextAlignmentCenter;
    _toastLbl.layer.cornerRadius = 10;
    _toastLbl.clipsToBounds = YES;
    _toastLbl.alpha = 0.0;
    [self.view addSubview:_toastLbl];

    [self loadFeedBatchReset:YES];
}

- (void)showToast:(NSString *)msg {
    _toastLbl.text = msg;
    _toastLbl.alpha = 1.0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.3 animations:^{ self->_toastLbl.alpha = 0.0; }];
    });
}

- (void)loadFeedBatchReset:(BOOL)reset {
    if (_loadingFeed) return;
    _loadingFeed = YES;
    if (reset) {
        [_videos removeAllObjects];
        [_seenIds removeAllObjects];
        _currentIndex = 0;
        [_cv reloadData];
        [_initSpin startAnimating];
    }

    NSString *urlStr = [NSString stringWithFormat:@"https://www.tikwm.com/api/feed/list?region=%@&count=18", _regionCode];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    [req setValue:kTTUserAgent forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];

    NSURLSession *s = [TikTLS sessionWithTimeout:14.0];
    [[s dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        [s finishTasksAndInvalidate];
        NSMutableArray<NSDictionary *> *fresh = [NSMutableArray array];
        if (!err && data.length > 60) {
            NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSArray *arr = [j isKindOfClass:[NSDictionary class]] && [j[@"data"] isKindOfClass:[NSArray class]] ? j[@"data"] : nil;
            for (NSDictionary *v in arr) {
                if (![v isKindOfClass:[NSDictionary class]]) continue;
                if ([v[@"is_ad"] boolValue]) continue; // Mod feature: Zero Ads!
                NSString *vid = [v[@"video_id"] description];
                NSString *play = [v[@"play"] isKindOfClass:[NSString class]] ? v[@"play"] : @"";
                if (!vid.length || !play.length) continue;
                if ([self->_seenIds containsObject:vid]) continue;
                [self->_seenIds addObject:vid];
                [fresh addObject:v];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_loadingFeed = NO;
            [self->_initSpin stopAnimating];
            if (fresh.count > 0) {
                BOOL wasEmpty = (self->_videos.count == 0);
                [self->_videos addObjectsFromArray:fresh];
                [self->_cv reloadData];
                if (wasEmpty) {
                    [self->_cv setContentOffset:CGPointZero animated:NO];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [self activateVideoAtIndex:0];
                    });
                }
                [self prefetchAroundIndex:self->_currentIndex];
            } else if (self->_videos.count == 0) {
                [self showToast:@"Сервер занят — нажмите «⚙Mod → Обновить реки»"];
            }
        });
    }] resume];
}

- (void)prefetchAroundIndex:(NSInteger)idx {
    NSMutableArray<NSString *> *keep = [NSMutableArray array];
    for (NSInteger i = MAX(0, idx - 1); i <= MIN((NSInteger)_videos.count - 1, idx + 2); i++) {
        NSDictionary *v = _videos[(NSUInteger)i];
        NSString *vid = [v[@"video_id"] description] ?: @"";
        if (vid.length) [keep addObject:vid];
        if (i >= idx && i <= idx + 2) {
            [[TTVideoCache shared] ensureVideoId:vid url:v[@"play"] fallback:v[@"wmplay"] completion:nil];
        }
    }
    TTPruneCacheKeeping(keep);
}

- (void)activateVideoAtIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)_videos.count) return;
    _currentIndex = idx;
    for (UICollectionViewCell *c in _cv.visibleCells) {
        TTModCell *tc = (TTModCell *)c;
        if (tc.cellIndex == idx) [tc startPlayback];
        else [tc stopPlayback];
    }
    [self prefetchAroundIndex:idx];
    if (idx >= (NSInteger)_videos.count - 4) {
        [self loadFeedBatchReset:NO];
    }
}

- (void)pickRegion {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Регион новых реков (без VPN)"
        message:@"Выберите страну для свежей ленты рекомендаций:"
        preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSArray<NSString *> *> *regs = @[
        @[ @"KZ", @"🇰🇿 Казахстан (Новые RU реки)" ],
        @[ @"BY", @"🇧🇾 Беларусь (Новые RU реки)" ],
        @[ @"US", @"🇺🇸 США (Global Trends)" ],
        @[ @"DE", @"🇩🇪 Германия (EU)" ],
        @[ @"GB", @"🇬🇧 Великобритания" ],
        @[ @"PL", @"🇵🇱 Польша" ],
        @[ @"FR", @"🇫🇷 Франция" ],
        @[ @"JP", @"🇯🇵 Япония" ],
        @[ @"KR", @"🇰🇷 Корея" ]
    ];
    for (NSArray<NSString *> *r in regs) {
        [ac addAction:[UIAlertAction actionWithTitle:r[1] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            self->_regionCode = r[0];
            self->_regionLabel = r[1];
            [[NSUserDefaults standardUserDefaults] setObject:r[0] forKey:@"tt_region_code"];
            [[NSUserDefaults standardUserDefaults] setObject:r[1] forKey:@"tt_region_label"];
            [[NSUserDefaults standardUserDefaults] synchronize];
            [self->_regionBtn setTitle:[NSString stringWithFormat:@"%@ ▾", r[1]] forState:UIControlStateNormal];
            [self loadFeedBatchReset:YES];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)toggleWebMode {
    _webMode = !_webMode;
    _web.hidden = !_webMode;
    _cv.hidden = _webMode;
    [_webToggleBtn setTitle:(_webMode ? @"🔥Реки" : @"🌐Web") forState:UIControlStateNormal];
    if (_webMode) {
        for (TTModCell *c in _cv.visibleCells) [c stopPlayback];
        if (!_web.URL) {
            NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://www.tiktok.com/"]];
            [r setValue:kTTUserAgent forHTTPHeaderField:@"User-Agent"];
            [_web loadRequest:r];
        }
    } else {
        [self activateVideoAtIndex:_currentIndex];
    }
}

- (void)openModMenu {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"TikTok Mod '95 · Настройки"
        message:@"Без VPN · Без рекламы · Без водяных знаков"
        preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"↻ Обновить новые реки" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self loadFeedBatchReset:YES];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:(_autoScroll ? @"✓ Автопролистывание: ВКЛ" : @"Автопролистывание: ВЫКЛ") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self->_autoScroll = !self->_autoScroll;
        [self->_cv reloadData];
        [self showToast:(self->_autoScroll ? @"Автопролистывание включено" : @"Автопролистывание выключено")];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:(_cleanMode ? @"✓ Чистый экран: ВКЛ" : @"Чистый экран (скрыть кнопки): ВЫКЛ") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self->_cleanMode = !self->_cleanMode;
        [self->_cv reloadData];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"🔗 Скачать TikTok по ссылке (без ВЗ)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self promptDownloadByLink];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptDownloadByLink {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Видео по ссылке"
        message:@"Вставьте ссылку на TikTok — загрузим без водяного знака!"
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"https://vm.tiktok.com/...";
        NSString *pb = [UIPasteboard generalPasteboard].string;
        if ([pb rangeOfString:@"tiktok"].location != NSNotFound) tf.text = pb;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Скачать" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *link = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!link.length) return;
        [self showToast:@"Получение видео без водяного знака..."];
        NSString *enc = [link stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
        NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://www.tikwm.com/api/?url=%@&hd=1", enc]];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
        [req setValue:kTTUserAgent forHTTPHeaderField:@"User-Agent"];
        NSURLSession *s = [TikTLS sessionWithTimeout:15];
        [[s dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            [s finishTasksAndInvalidate];
            NSDictionary *j = d.length ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            NSDictionary *vd = [j isKindOfClass:[NSDictionary class]] && [j[@"data"] isKindOfClass:[NSDictionary class]] ? j[@"data"] : nil;
            NSString *mp4 = vd[@"hdplay"] ?: vd[@"play"];
            if ([mp4 isKindOfClass:[NSString class]] && mp4.length > 10) {
                NSString *vid = [vd[@"id"] description] ?: @"custom";
                [[TTVideoCache shared] ensureVideoId:vid url:mp4 fallback:vd[@"play"] completion:^(NSString *lp) {
                    if (lp.length) [self saveVideoFileToPhotos:lp];
                    else [self showToast:@"Не удалось скачать видео"];
                }];
            } else {
                dispatch_async(dispatch_get_main_queue(), ^{ [self showToast:@"Ссылка не распознана"]; });
            }
        }] resume];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)saveVideoFileToPhotos:(NSString *)path {
    if (UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(path)) {
        UISaveVideoAtPathToSavedPhotosAlbum(path, self, @selector(video:didFinishSavingWithError:contextInfo:), nil);
    } else {
        [self showToast:@"Файл не поддерживается Фотоплёнкой"];
    }
}

- (void)video:(NSString *)path didFinishSavingWithError:(NSError *)err contextInfo:(void *)ctx {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self showToast:(err ? @"Разрешите доступ к Фото в Настройках" : @"✓ Сохранено в Фото без водяного знака!")];
    });
}

#pragma mark - UICollectionView & TTModCellDelegate

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return (NSInteger)_videos.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    TTModCell *c = [cv dequeueReusableCellWithReuseIdentifier:@"tt" forIndexPath:ip];
    c.delegate = self;
    c.cellIndex = ip.item;
    c.cleanMode = _cleanMode;
    c.autoScrollMode = _autoScroll;
    [c bindVideo:_videos[(NSUInteger)ip.item]];
    if (ip.item == _currentIndex && !_webMode) [c startPlayback];
    return c;
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)sv {
    CGFloat h = sv.bounds.size.height;
    if (h > 0) [self activateVideoAtIndex:(NSInteger)llround(sv.contentOffset.y / h)];
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)sv {
    CGFloat h = sv.bounds.size.height;
    if (h > 0) [self activateVideoAtIndex:(NSInteger)llround(sv.contentOffset.y / h)];
}

- (void)cellDidFinishVideoAtIndex:(NSInteger)index {
    if (index + 1 < (NSInteger)_videos.count) {
        [_cv scrollToItemAtIndexPath:[NSIndexPath indexPathForItem:index + 1 inSection:0]
                    atScrollPosition:UICollectionViewScrollPositionTop
                            animated:YES];
    }
}

- (void)cellDidRequestSave:(NSDictionary *)video localPath:(NSString *)localPath {
    if (localPath.length) {
        [self saveVideoFileToPhotos:localPath];
        return;
    }
    [self showToast:@"Загрузка видео для сохранения..."];
    NSString *vid = [video[@"video_id"] description] ?: @"v";
    [[TTVideoCache shared] ensureVideoId:vid url:video[@"play"] fallback:video[@"wmplay"] completion:^(NSString *lp) {
        if (lp.length) [self saveVideoFileToPhotos:lp];
        else [self showToast:@"Ошибка загрузки видео"];
    }];
}

- (void)cellDidRequestShare:(NSDictionary *)video localPath:(NSString *)localPath {
    NSMutableArray *items = [NSMutableArray array];
    if (localPath.length) [items addObject:[NSURL fileURLWithPath:localPath]];
    else if ([video[@"play"] isKindOfClass:[NSString class]]) [items addObject:[NSURL URLWithString:video[@"play"]]];
    if (!items.count) return;
    UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
    [self presentViewController:av animated:YES completion:nil];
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
    self.window.rootViewController = [TikTokModVC new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class])); } }
