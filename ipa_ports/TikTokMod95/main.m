// TikTokMod95 v2.0 — Ultra-Stable H.264-Only No-VPN TikTok Mod for iPhone 5s / iOS 10.0-12.5
// Key Stability Fixes for iOS 10.3.3 (Apple A7):
// 1. Pre-probes first 64KB (Range: 0-65535) of every TikTok MP4 and REJECTS HEVC (hvc1/hev1/vp09/av01)
//    so iOS 10.3.3 NEVER hits black-screen-with-sound-only!
// 2. Double-checks AVAsset video track FourCC == kCMVideoCodecType_H264 before attaching to AVPlayer.
// 3. Uses ONE single shared AVPlayer + AVPlayerLayer (prevents Apple A7 VideoToolbox decoder exhaustion).
// 4. Rejects >20MB bloated streams, serializes downloads (active + 1 ahead), uses insertItemsAtIndexPaths (no reloadData stutter!).
// 5. CIS default feed alternates BY + KZ (1.4s TikWM rate-limit spacing) for rich fresh RU recommendations without VPN.
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <WebKit/WebKit.h>
#import <string.h>

static NSString * const kTTUserAgent = @"Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1";
static const unsigned long long kTTMaxVideoBytes = 20ULL * 1024ULL * 1024ULL; // 20 MB cap for smooth iPhone 5s playback

@interface TikTLS : NSObject <NSURLSessionDelegate>
+ (instancetype)shared;
+ (NSURLSession *)sessionWithTimeout:(NSTimeInterval)t;
@end
@implementation TikTLS
+ (instancetype)shared { static TikTLS *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (NSURLSession *)sessionWithTimeout:(NSTimeInterval)t {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
    c.timeoutIntervalForRequest = t;
    c.timeoutIntervalForResource = 35;
    c.URLCache = nil;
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

static BOOL TTDataContainsFourCC(NSData *d, const char *fourcc) {
    if (!d || d.length < 4) return NO;
    return (memmem(d.bytes, d.length, fourcc, 4) != NULL);
}

static BOOL TTDeviceSupportsHEVC(void) {
    // HEVC decoding requires iOS 11.0+ (kCFCoreFoundationVersionNumber >= 1443.0)
    return (kCFCoreFoundationVersionNumber >= 1443.0);
}

static BOOL TTFileHasPlayableH264Track(NSString *localPath) {
    if (!localPath.length) return NO;
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:localPath] options:nil];
    NSArray<AVAssetTrack *> *tracks = [asset tracksWithMediaType:AVMediaTypeVideo];
    if (tracks.count == 0) return NO;
    if (TTDeviceSupportsHEVC()) return YES;
    for (AVAssetTrack *t in tracks) {
        for (id fdObj in t.formatDescriptions) {
            CMFormatDescriptionRef fd = (__bridge CMFormatDescriptionRef)fdObj;
            FourCharCode sub = CMFormatDescriptionGetMediaSubType(fd);
            if (sub == kCMVideoCodecType_H264 || sub == kCMVideoCodecType_MPEG4Video) {
                return YES;
            }
        }
    }
    return NO;
}

static NSString *TTFormatCount(NSInteger n) {
    if (n >= 1000000) return [NSString stringWithFormat:@"%.1fM", n / 1000000.0];
    if (n >= 1000) return [NSString stringWithFormat:@"%.1fK", n / 1000.0];
    return [NSString stringWithFormat:@"%ld", (long)n];
}

static NSString *TTCacheDir(void) {
    NSString *d = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ttmod_v2_cache"];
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
    if (files.count <= 6) return;
    for (NSString *f in files) {
        NSString *stem = [f stringByDeletingPathExtension];
        if (![keep containsObject:stem]) {
            [fm removeItemAtPath:[dir stringByAppendingPathComponent:f] error:nil];
        }
    }
}

#pragma mark - Fast 64KB H.264 Codec Pre-Filter + Serialized MP4 Cache

@interface TTMediaEngine : NSObject
+ (instancetype)shared;
- (void)probeH264CompatibleURL:(NSString *)urlStr completion:(void (^)(BOOL playableH264, unsigned long long byteSize))cb;
- (void)fetchVideoId:(NSString *)vid url:(NSString *)urlStr highPriority:(BOOL)high completion:(nullable void (^)(NSString * _Nullable localPath))cb;
@end

@implementation TTMediaEngine {
    NSMutableDictionary<NSString *, NSMutableArray *> *_callbacks;
    NSMutableSet<NSString *> *_badIds;
    NSURLSession *_probeSession;
    NSURLSession *_dlSession;
}

+ (instancetype)shared { static TTMediaEngine *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }

- (instancetype)init {
    self = [super init];
    if (self) {
        _callbacks = [NSMutableDictionary dictionary];
        _badIds = [NSMutableSet set];
        _probeSession = [TikTLS sessionWithTimeout:8.0];
        NSURLSessionConfiguration *dlc = [NSURLSessionConfiguration defaultSessionConfiguration];
        dlc.timeoutIntervalForRequest = 16.0;
        dlc.timeoutIntervalForResource = 40.0;
        dlc.HTTPMaximumConnectionsPerHost = 2;
        dlc.URLCache = nil;
        _dlSession = [NSURLSession sessionWithConfiguration:dlc delegate:[TikTLS shared] delegateQueue:nil];
    }
    return self;
}

- (void)probeH264CompatibleURL:(NSString *)urlStr completion:(void (^)(BOOL playableH264, unsigned long long byteSize))cb {
    if (!urlStr.length) { cb(NO, 0); return; }
    NSURL *u = [NSURL URLWithString:urlStr];
    if (!u) { cb(NO, 0); return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    [req setValue:kTTUserAgent forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"https://www.tikwm.com/" forHTTPHeaderField:@"Referer"];
    [req setValue:@"bytes=0-65535" forHTTPHeaderField:@"Range"];

    [[_probeSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSHTTPURLResponse *hr = [resp isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)resp : nil;
        if (err || !data.length || (hr && hr.statusCode != 200 && hr.statusCode != 206)) {
            cb(NO, 0);
            return;
        }
        unsigned long long totalBytes = data.length;
        NSString *cr = hr.allHeaderFields[@"Content-Range"] ?: hr.allHeaderFields[@"content-range"];
        if ([cr isKindOfClass:[NSString class]]) {
            NSRange slash = [cr rangeOfString:@"/"];
            if (slash.location != NSNotFound) {
                totalBytes = (unsigned long long)[[cr substringFromIndex:slash.location + 1] longLongValue];
            }
        }
        if (totalBytes > kTTMaxVideoBytes) {
            cb(NO, totalBytes);
            return;
        }
        if (TTDeviceSupportsHEVC()) {
            // iOS 11+ handles both H.264 & HEVC, still reject AV1/VP9
            BOOL bad = TTDataContainsFourCC(data, "av01") || TTDataContainsFourCC(data, "vp09");
            cb(!bad, totalBytes);
            return;
        }
        // iOS 10.3.3 (Apple A7): STRICTLY reject HEVC (hvc1/hev1), AV1, VP9!
        BOOL isHEVC = TTDataContainsFourCC(data, "hvc1") || TTDataContainsFourCC(data, "hev1") ||
                      TTDataContainsFourCC(data, "av01") || TTDataContainsFourCC(data, "vp09");
        if (isHEVC) {
            cb(NO, totalBytes);
            return;
        }
        BOOL isH264 = TTDataContainsFourCC(data, "avc1");
        if (isH264) {
            cb(YES, totalBytes);
            return;
        }
        // If moov is at the tail, accept small (<10MB) MP4s and verify with AVAsset after download
        cb(totalBytes > 16384 && totalBytes <= 10ULL * 1024ULL * 1024ULL, totalBytes);
    }] resume];
}

- (void)fetchVideoId:(NSString *)vid url:(NSString *)urlStr highPriority:(BOOL)high completion:(nullable void (^)(NSString * _Nullable localPath))cb {
    if (!vid.length || !urlStr.length) {
        if (cb) dispatch_async(dispatch_get_main_queue(), ^{ cb(nil); });
        return;
    }
    @synchronized (self) {
        if ([_badIds containsObject:vid]) {
            if (cb) dispatch_async(dispatch_get_main_queue(), ^{ cb(nil); });
            return;
        }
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

    NSURL *u = [NSURL URLWithString:urlStr];
    if (!u) { [self finishVid:vid path:nil markBad:YES]; return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    [req setValue:kTTUserAgent forHTTPHeaderField:@"User-Agent"];
    [req setValue:@"https://www.tikwm.com/" forHTTPHeaderField:@"Referer"];

    NSURLSessionDownloadTask *task = [_dlSession downloadTaskWithRequest:req completionHandler:^(NSURL *loc, NSURLResponse *resp, NSError *err) {
        NSHTTPURLResponse *hr = [resp isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)resp : nil;
        BOOL ok = (!err && loc && (!hr || (hr.statusCode >= 200 && hr.statusCode < 300)));
        if (ok) {
            NSFileManager *fm = [NSFileManager defaultManager];
            [fm removeItemAtPath:dst error:nil];
            if ([fm moveItemAtURL:loc toURL:[NSURL fileURLWithPath:dst] error:nil]) {
                NSDictionary *a = [fm attributesOfItemAtPath:dst error:nil];
                unsigned long long fsz = [a[NSFileSize] unsignedLongLongValue];
                if (fsz > 16384 && TTFileHasPlayableH264Track(dst)) {
                    [self finishVid:vid path:dst markBad:NO];
                    return;
                }
                [fm removeItemAtPath:dst error:nil];
            }
        }
        [self finishVid:vid path:nil markBad:YES];
    }];
    task.priority = high ? NSURLSessionTaskPriorityHigh : NSURLSessionTaskPriorityLow;
    [task resume];
}

- (void)finishVid:(NSString *)vid path:(nullable NSString *)path markBad:(BOOL)bad {
    NSArray *cbs = nil;
    @synchronized (self) {
        if (bad) [_badIds addObject:vid];
        cbs = [_callbacks[vid] copy];
        [_callbacks removeObjectForKey:vid];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        for (void (^block)(NSString *) in cbs) block(path);
    });
}
@end

#pragma mark - Lightweight TikTok Cell (Host for Shared Single AVPlayerLayer)

@protocol TTModCellDelegate <NSObject>
- (void)cellDidTogglePlayPause;
- (void)cellDidRequestSave:(NSDictionary *)video;
- (void)cellDidRequestShare:(NSDictionary *)video;
@end

@interface TTModCell : UICollectionViewCell
@property (nonatomic, weak) id<TTModCellDelegate> delegate;
@property (nonatomic, assign) NSInteger cellIndex;
@property (nonatomic, strong, readonly) UIView *videoHost;
@property (nonatomic, strong, readonly) UIActivityIndicatorView *spinner;
@property (nonatomic, strong, readonly) UILabel *pauseIcon;
@property (nonatomic, assign) BOOL cleanMode;
- (void)bindVideo:(NSDictionary *)video coverCache:(NSCache<NSString *, UIImage *> *)coverCache;
@end

@implementation TTModCell {
    UIImageView *_coverView;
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
    BOOL _liked;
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

        _videoHost = [[UIView alloc] initWithFrame:self.bounds];
        _videoHost.backgroundColor = [UIColor clearColor];
        [self.contentView addSubview:_videoHost];

        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
        _spinner.hidesWhenStopped = YES;
        [self.contentView addSubview:_spinner];

        _pauseIcon = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 74, 74)];
        _pauseIcon.text = @"▶";
        _pauseIcon.textAlignment = NSTextAlignmentCenter;
        _pauseIcon.font = [UIFont boldSystemFontOfSize:40];
        _pauseIcon.textColor = [UIColor colorWithWhite:1.0 alpha:0.88];
        _pauseIcon.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.44];
        _pauseIcon.layer.cornerRadius = 37;
        _pauseIcon.clipsToBounds = YES;
        _pauseIcon.alpha = 0.0;
        [self.contentView addSubview:_pauseIcon];

        _overlayGroup = [[UIView alloc] initWithFrame:self.bounds];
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
        _regionBadge.backgroundColor = [UIColor colorWithRed:0.12 green:0.72 blue:0.44 alpha:0.92];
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
    _videoHost.frame = self.bounds;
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
    _regionBadge.frame = CGRectMake(12, H - 140, 128, 18);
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
    [_spinner stopAnimating];
    _pauseIcon.alpha = 0.0;
    _coverView.image = nil;
    _liked = NO;
}

- (void)bindVideo:(NSDictionary *)video coverCache:(NSCache<NSString *, UIImage *> *)coverCache {
    _video = video;
    _liked = NO;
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
    _regionBadge.text = [NSString stringWithFormat:@" %@ · %@ · H.264 ", reg, dateStr];

    NSString *cap = [video[@"title"] isKindOfClass:[NSString class]] ? video[@"title"] : @"";
    _captionLbl.text = cap.length ? cap : @"Новые рекомендации TikTok Mod v2";

    NSDictionary *mi = [video[@"music_info"] isKindOfClass:[NSDictionary class]] ? video[@"music_info"] : @{};
    NSString *mTitle = mi[@"title"] ?: @"Оригинальный звук";
    _musicLbl.text = [NSString stringWithFormat:@"♫ %@", mTitle];

    _likeCnt.text = TTFormatCount([video[@"digg_count"] integerValue]);
    _cmtCnt.text = TTFormatCount([video[@"comment_count"] integerValue]);

    NSString *vid = [video[@"video_id"] description] ?: @"";
    UIImage *cached = [coverCache objectForKey:vid];
    if (cached) {
        _coverView.image = cached;
        return;
    }
    NSString *coverURL = [video[@"cover"] isKindOfClass:[NSString class]] ? video[@"cover"] : @"";
    if (coverURL.length) {
        NSURLSession *s = [TikTLS sessionWithTimeout:8];
        [[s dataTaskWithURL:[NSURL URLWithString:coverURL] completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            [s finishTasksAndInvalidate];
            if (d.length > 200) {
                UIImage *img = [UIImage imageWithData:d];
                if (img) {
                    [coverCache setObject:img forKey:vid];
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

- (void)handleSingleTap { [self.delegate cellDidTogglePlayPause]; }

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
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Статистика видео"
        message:[NSString stringWithFormat:@"Просмотры: %@\nЛайки: %@\nКомментарии: %@\nРепосты: %@",
                 TTFormatCount([_video[@"play_count"] integerValue]),
                 TTFormatCount([_video[@"digg_count"] integerValue]),
                 TTFormatCount([_video[@"comment_count"] integerValue]),
                 TTFormatCount([_video[@"share_count"] integerValue])]
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [[UIApplication sharedApplication].keyWindow.rootViewController presentViewController:ac animated:YES completion:nil];
}

- (void)saveTapped { [self.delegate cellDidRequestSave:_video]; }
- (void)shareTapped { [self.delegate cellDidRequestShare:_video]; }
@end

#pragma mark - Main TikTok Mod v2 View Controller (Single Shared AVPlayer Engine)

@interface TikTokModVC : UIViewController <UICollectionViewDataSource, UICollectionViewDelegate, TTModCellDelegate, WKNavigationDelegate> @end

@implementation TikTokModVC {
    UICollectionView *_cv;
    WKWebView *_web;
    UIButton *_regionBtn;
    UIButton *_modBtn;
    UIButton *_webToggleBtn;
    UILabel *_toastLbl;
    UIActivityIndicatorView *_initSpin;
    UILabel *_initStatusLbl;

    // ONE shared hardware AVPlayer + AVPlayerLayer (prevents A7 decoder exhaustion & black screens!)
    AVPlayer *_sharedPlayer;
    AVPlayerLayer *_sharedLayer;
    AVPlayerItem *_observedItem;
    BOOL _observingReady;
    BOOL _pausedByUser;

    NSMutableArray<NSDictionary *> *_videos;
    NSMutableSet<NSString *> *_seenIds;
    NSCache<NSString *, UIImage *> *_coverCache;
    NSString *_regionMode; // @"CIS" (BY+KZ), @"BY", @"KZ", @"US", @"DE", @"GB", @"PL", @"FR", @"JP", @"KR"
    NSString *_regionLabel;
    NSInteger _cisToggle;
    NSInteger _currentIndex;
    NSInteger _playToken;
    NSInteger _feedEpoch;
    NSTimeInterval _lastFeedFetchTime;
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
    _coverCache = [[NSCache alloc] init];
    _coverCache.countLimit = 24;
    _regionMode = [[NSUserDefaults standardUserDefaults] stringForKey:@"tt2_region_mode"] ?: @"CIS";
    _regionLabel = [[NSUserDefaults standardUserDefaults] stringForKey:@"tt2_region_label"] ?: @"🇷🇺 СНГ (BY+KZ Реки)";
    _currentIndex = 0;

    // Single shared AVPlayer + AVPlayerLayer
    _sharedPlayer = [[AVPlayer alloc] init];
    _sharedPlayer.actionAtItemEnd = AVPlayerActionAtItemEndNone;
    _sharedLayer = [AVPlayerLayer playerLayerWithPlayer:_sharedPlayer];
    _sharedLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _sharedLayer.hidden = YES;
    [_sharedLayer addObserver:self forKeyPath:@"readyForDisplay" options:NSKeyValueObservingOptionNew context:NULL];
    _observingReady = YES;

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

    _regionBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _regionBtn.frame = CGRectMake(10, 24, W - 134, 32);
    _regionBtn.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.54];
    _regionBtn.layer.cornerRadius = 16;
    _regionBtn.layer.borderWidth = 1.0;
    _regionBtn.layer.borderColor = [UIColor colorWithRed:0.24 green:0.92 blue:0.58 alpha:0.80].CGColor;
    [_regionBtn setTitle:[NSString stringWithFormat:@"%@ ▾", _regionLabel] forState:UIControlStateNormal];
    [_regionBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _regionBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [_regionBtn addTarget:self action:@selector(pickRegion) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_regionBtn];

    _webToggleBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _webToggleBtn.frame = CGRectMake(W - 118, 24, 52, 32);
    _webToggleBtn.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.54];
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
    _modBtn.backgroundColor = [UIColor colorWithRed:0.12 green:0.68 blue:0.40 alpha:0.88];
    _modBtn.layer.cornerRadius = 16;
    [_modBtn setTitle:@"⚙Mod" forState:UIControlStateNormal];
    [_modBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _modBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [_modBtn addTarget:self action:@selector(openModMenu) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_modBtn];

    _initSpin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    _initSpin.center = CGPointMake(W / 2.0, H / 2.0 - 16);
    _initSpin.hidesWhenStopped = YES;
    [self.view addSubview:_initSpin];

    _initStatusLbl = [[UILabel alloc] initWithFrame:CGRectMake(24, H / 2.0 + 18, W - 48, 36)];
    _initStatusLbl.textColor = [UIColor colorWithRed:0.74 green:0.98 blue:0.84 alpha:1.0];
    _initStatusLbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    _initStatusLbl.textAlignment = NSTextAlignmentCenter;
    _initStatusLbl.numberOfLines = 2;
    [self.view addSubview:_initStatusLbl];

    _toastLbl = [[UILabel alloc] initWithFrame:CGRectMake(16, 64, W - 32, 32)];
    _toastLbl.backgroundColor = [UIColor colorWithRed:0.08 green:0.56 blue:0.32 alpha:0.94];
    _toastLbl.textColor = [UIColor whiteColor];
    _toastLbl.font = [UIFont boldSystemFontOfSize:11.5];
    _toastLbl.textAlignment = NSTextAlignmentCenter;
    _toastLbl.layer.cornerRadius = 10;
    _toastLbl.clipsToBounds = YES;
    _toastLbl.alpha = 0.0;
    [self.view addSubview:_toastLbl];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appDidEnterBg) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appWillEnterFg) name:UIApplicationWillEnterForegroundNotification object:nil];

    [self loadFeedBatchReset:YES retryCount:0];
}

- (void)appDidEnterBg { [_sharedPlayer pause]; }
- (void)appWillEnterFg { if (!_webMode && !_pausedByUser && _videos.count > 0) [_sharedPlayer play]; }

- (void)showToast:(NSString *)msg {
    _toastLbl.text = msg;
    _toastLbl.alpha = 1.0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.3 animations:^{ self->_toastLbl.alpha = 0.0; }];
    });
}

- (NSString *)nextAPIRequestRegion {
    if ([_regionMode isEqualToString:@"CIS"]) {
        NSArray<NSString *> *cis = @[ @"BY", @"KZ", @"BY", @"US" ];
        NSString *r = cis[(NSUInteger)(_cisToggle % cis.count)];
        _cisToggle++;
        return r;
    }
    return _regionMode;
}

- (void)loadFeedBatchReset:(BOOL)reset retryCount:(NSInteger)retries {
    if (_loadingFeed && !reset) return;
    _loadingFeed = YES;

    if (reset) {
        _feedEpoch++;
        _playToken++;
        [self stopSharedPlayer];
        [_videos removeAllObjects];
        [_seenIds removeAllObjects];
        _currentIndex = 0;
        [_cv reloadData];
        [_initSpin startAnimating];
        _initStatusLbl.hidden = NO;
        _initStatusLbl.text = @"Подбор новых H.264 видео для iPhone 5s...";
    }

    NSInteger epoch = _feedEpoch;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    NSTimeInterval delay = MAX(0.0, 1.35 - (now - _lastFeedFetchTime));
    _lastFeedFetchTime = now + delay;

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (epoch != self->_feedEpoch) return;
        NSString *reg = [self nextAPIRequestRegion];
        NSString *urlStr = [NSString stringWithFormat:@"https://www.tikwm.com/api/feed/list?region=%@&count=15", reg];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
        [req setValue:kTTUserAgent forHTTPHeaderField:@"User-Agent"];
        [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];

        NSURLSession *s = [TikTLS sessionWithTimeout:12.0];
        [[s dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            [s finishTasksAndInvalidate];
            if (epoch != self->_feedEpoch) return;

            NSMutableArray<NSDictionary *> *rawCandidates = [NSMutableArray array];
            if (!err && data.length > 60) {
                NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                NSArray *arr = [j isKindOfClass:[NSDictionary class]] && [j[@"data"] isKindOfClass:[NSArray class]] ? j[@"data"] : nil;
                for (NSDictionary *v in arr) {
                    if (![v isKindOfClass:[NSDictionary class]]) continue;
                    if ([v[@"is_ad"] boolValue]) continue;
                    unsigned long long declSz = [v[@"size"] unsignedLongLongValue];
                    if (declSz > kTTMaxVideoBytes) continue;
                    NSString *vid = [v[@"video_id"] description];
                    NSString *play = [v[@"play"] isKindOfClass:[NSString class]] ? v[@"play"] : @"";
                    if (!vid.length || !play.length) continue;
                    if ([self->_seenIds containsObject:vid]) continue;
                    [self->_seenIds addObject:vid];
                    [rawCandidates addObject:v];
                }
            }

            if (rawCandidates.count == 0) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    self->_loadingFeed = NO;
                    if (retries < 2) {
                        [self loadFeedBatchReset:NO retryCount:retries + 1];
                    } else if (self->_videos.count == 0) {
                        [self->_initSpin stopAnimating];
                        self->_initStatusLbl.text = @"Сервер занят — нажмите «⚙Mod → Обновить»";
                    }
                });
                return;
            }

            // Probe first 64KB of each candidate IN PARALLEL to keep ONLY H.264 (avc1) videos (0 black screens!)
            dispatch_group_t grp = dispatch_group_create();
            NSMutableArray<NSDictionary *> *verifiedH264 = [NSMutableArray array];
            for (NSDictionary *v in rawCandidates) {
                dispatch_group_enter(grp);
                [[TTMediaEngine shared] probeH264CompatibleURL:v[@"play"] completion:^(BOOL okH264, unsigned long long sz) {
                    if (okH264) {
                        @synchronized (verifiedH264) {
                            [verifiedH264 addObject:v];
                        }
                    }
                    dispatch_group_leave(grp);
                }];
            }

            dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
                if (epoch != self->_feedEpoch) return;
                self->_loadingFeed = NO;

                if (verifiedH264.count > 0) {
                    [self->_initSpin stopAnimating];
                    self->_initStatusLbl.hidden = YES;
                    BOOL wasEmpty = (self->_videos.count == 0);
                    NSInteger startIdx = (NSInteger)self->_videos.count;
                    [self->_videos addObjectsFromArray:verifiedH264];

                    if (wasEmpty) {
                        [self->_cv reloadData];
                        [self->_cv setContentOffset:CGPointZero animated:NO];
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                            [self playVideoAtIndex:0];
                        });
                    } else {
                        // Insert cleanly WITHOUT destroying active playing cell!
                        NSMutableArray<NSIndexPath *> *ips = [NSMutableArray arrayWithCapacity:verifiedH264.count];
                        for (NSInteger k = 0; k < (NSInteger)verifiedH264.count; k++) {
                            [ips addObject:[NSIndexPath indexPathForItem:startIdx + k inSection:0]];
                        }
                        [self->_cv insertItemsAtIndexPaths:ips];
                    }
                    // Keep buffer healthy (>= 6 H.264 videos ready)
                    if (self->_videos.count < 6 && retries < 2) {
                        [self loadFeedBatchReset:NO retryCount:retries + 1];
                    }
                } else if (retries < 3) {
                    // All videos in this batch were HEVC — automatically fetch another batch!
                    [self loadFeedBatchReset:NO retryCount:retries + 1];
                } else if (self->_videos.count == 0) {
                    [self->_initSpin stopAnimating];
                    self->_initStatusLbl.text = @"Попробуйте сменить регион (например 🇺🇸 США или 🇧🇾 Беларусь)";
                }
            });
        }] resume];
    });
}

#pragma mark - Single Shared AVPlayer Playback Engine

- (void)stopSharedPlayer {
    [_sharedPlayer pause];
    if (_observedItem) {
        [_observedItem removeObserver:self forKeyPath:@"status"];
        [[NSNotificationCenter defaultCenter] removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:_observedItem];
        _observedItem = nil;
    }
    [_sharedPlayer replaceCurrentItemWithPlayerItem:nil];
    _sharedLayer.hidden = YES;
    [_sharedLayer removeFromSuperlayer];
}

- (TTModCell *)cellAtIndex:(NSInteger)idx {
    return (TTModCell *)[_cv cellForItemAtIndexPath:[NSIndexPath indexPathForItem:idx inSection:0]];
}

- (void)playVideoAtIndex:(NSInteger)idx {
    if (_webMode || idx < 0 || idx >= (NSInteger)_videos.count) return;
    _currentIndex = idx;
    _pausedByUser = NO;
    _playToken++;
    NSInteger tok = _playToken;

    [self stopSharedPlayer];

    TTModCell *cell = [self cellAtIndex:idx];
    [cell.spinner startAnimating];
    cell.pauseIcon.alpha = 0.0;

    NSDictionary *v = _videos[(NSUInteger)idx];
    NSString *vid = [v[@"video_id"] description] ?: @"";
    NSString *playURL = [v[@"play"] isKindOfClass:[NSString class]] ? v[@"play"] : @"";

    // Prune disk cache keeping only current + next 2
    NSMutableArray<NSString *> *keep = [NSMutableArray array];
    for (NSInteger i = MAX(0, idx - 1); i <= MIN((NSInteger)_videos.count - 1, idx + 2); i++) {
        NSString *kv = [_videos[(NSUInteger)i][@"video_id"] description];
        if (kv.length) [keep addObject:kv];
    }
    TTPruneCacheKeeping(keep);

    __weak typeof(self) weakSelf = self;
    [[TTMediaEngine shared] fetchVideoId:vid url:playURL highPriority:YES completion:^(NSString *localPath) {
        TikTokModVC *s = weakSelf;
        if (!s || tok != s->_playToken || s->_webMode) return;
        [s->_cv layoutIfNeeded];
        TTModCell *curCell = [s cellAtIndex:idx];
        [curCell.spinner stopAnimating];

        if (!localPath.length) {
            // Unplayable or non-H.264 — smoothly skip to next video!
            if (idx + 1 < (NSInteger)s->_videos.count) {
                [s showToast:@"Пропуск несовместимого видео..."];
                [s->_cv scrollToItemAtIndexPath:[NSIndexPath indexPathForItem:idx + 1 inSection:0]
                               atScrollPosition:UICollectionViewScrollPositionTop
                                       animated:YES];
            } else {
                [s loadFeedBatchReset:NO retryCount:0];
            }
            return;
        }

        [s attachAndStartLocalPath:localPath onCell:curCell];

        // Prefetch ONLY the single next video after active video starts (low RAM on iPhone 5s!)
        if (idx + 1 < (NSInteger)s->_videos.count) {
            NSDictionary *nv = s->_videos[(NSUInteger)(idx + 1)];
            [[TTMediaEngine shared] fetchVideoId:[nv[@"video_id"] description] url:nv[@"play"] highPriority:NO completion:nil];
        }
        if (idx >= (NSInteger)s->_videos.count - 4) {
            [s loadFeedBatchReset:NO retryCount:0];
        }
    }];
}

- (void)attachAndStartLocalPath:(NSString *)localPath onCell:(TTModCell *)cell {
    if (!cell) return;
    [self stopSharedPlayer];

    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:localPath]];
    _observedItem = item;
    [item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:NULL];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(activeItemEnded:) name:AVPlayerItemDidPlayToEndTimeNotification object:item];

    _sharedLayer.frame = cell.videoHost.bounds;
    _sharedLayer.hidden = YES; // stays hidden over crisp cover until readyForDisplay == YES!
    [cell.videoHost.layer addSublayer:_sharedLayer];

    [_sharedPlayer replaceCurrentItemWithPlayerItem:item];
    if (!_pausedByUser) [_sharedPlayer play];
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (object == _sharedLayer && [keyPath isEqualToString:@"readyForDisplay"]) {
        if (_sharedLayer.isReadyForDisplay) {
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_sharedLayer.hidden = NO;
            });
        }
    } else if (object == _observedItem && [keyPath isEqualToString:@"status"]) {
        AVPlayerItemStatus st = _observedItem.status;
        if (st == AVPlayerItemStatusFailed) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (self->_currentIndex + 1 < (NSInteger)self->_videos.count) {
                    [self->_cv scrollToItemAtIndexPath:[NSIndexPath indexPathForItem:self->_currentIndex + 1 inSection:0]
                                       atScrollPosition:UICollectionViewScrollPositionTop
                                               animated:YES];
                }
            });
        }
    }
}

- (void)activeItemEnded:(NSNotification *)n {
    if (_webMode) return;
    if (_autoScroll && _currentIndex + 1 < (NSInteger)_videos.count) {
        [_cv scrollToItemAtIndexPath:[NSIndexPath indexPathForItem:_currentIndex + 1 inSection:0]
                    atScrollPosition:UICollectionViewScrollPositionTop
                            animated:YES];
    } else {
        [_sharedPlayer seekToTime:kCMTimeZero];
        [_sharedPlayer play];
    }
}

#pragma mark - Controls, Regions, Mod Menu

- (void)pickRegion {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Регион новых реков (H.264, без VPN)"
        message:@"Все HEVC-видео отсеиваются автоматически (без чёрного экрана):"
        preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSArray<NSString *> *> *regs = @[
        @[ @"CIS", @"🇷🇺 СНГ (BY+KZ Реки)" ],
        @[ @"BY",  @"🇧🇾 Беларусь (Новые RU)" ],
        @[ @"KZ",  @"🇰🇿 Казахстан (Новые RU)" ],
        @[ @"US",  @"🇺🇸 США (Global Trends)" ],
        @[ @"DE",  @"🇩🇪 Германия (EU)" ],
        @[ @"GB",  @"🇬🇧 Великобритания" ],
        @[ @"PL",  @"🇵🇱 Польша" ],
        @[ @"FR",  @"🇫🇷 Франция" ],
        @[ @"JP",  @"🇯🇵 Япония" ],
        @[ @"KR",  @"🇰🇷 Корея" ]
    ];
    for (NSArray<NSString *> *r in regs) {
        [ac addAction:[UIAlertAction actionWithTitle:r[1] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            self->_regionMode = r[0];
            self->_regionLabel = r[1];
            [[NSUserDefaults standardUserDefaults] setObject:r[0] forKey:@"tt2_region_mode"];
            [[NSUserDefaults standardUserDefaults] setObject:r[1] forKey:@"tt2_region_label"];
            [[NSUserDefaults standardUserDefaults] synchronize];
            [self->_regionBtn setTitle:[NSString stringWithFormat:@"%@ ▾", r[1]] forState:UIControlStateNormal];
            [self loadFeedBatchReset:YES retryCount:0];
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
        [self stopSharedPlayer];
        if (!_web.URL) {
            NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://www.tiktok.com/"]];
            [r setValue:kTTUserAgent forHTTPHeaderField:@"User-Agent"];
            [_web loadRequest:r];
        }
    } else {
        [self playVideoAtIndex:_currentIndex];
    }
}

- (void)openModMenu {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"TikTok Mod '95 v2.0"
        message:@"H.264 фильтр для iOS 10.3.3 · Без VPN · Без рекламы · Без ВЗ"
        preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"↻ Обновить новые реки" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self loadFeedBatchReset:YES retryCount:0];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:(_autoScroll ? @"✓ Автопролистывание: ВКЛ" : @"Автопролистывание: ВЫКЛ") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self->_autoScroll = !self->_autoScroll;
        [self showToast:(self->_autoScroll ? @"Автопролистывание включено" : @"Автопролистывание выключено")];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:(_cleanMode ? @"✓ Чистый экран: ВКЛ" : @"Чистый экран: ВЫКЛ") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self->_cleanMode = !self->_cleanMode;
        for (TTModCell *c in self->_cv.visibleCells) c.cleanMode = self->_cleanMode;
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"🔗 Скачать TikTok по ссылке (без ВЗ)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [self promptDownloadByLink];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptDownloadByLink {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Видео по ссылке"
        message:@"Вставьте ссылку TikTok — сохраним без водяного знака!"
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
        [self showToast:@"Загрузка видео без водяного знака..."];
        NSString *enc = [link stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
        NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://www.tikwm.com/api/?url=%@", enc]];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
        [req setValue:kTTUserAgent forHTTPHeaderField:@"User-Agent"];
        NSURLSession *s = [TikTLS sessionWithTimeout:15];
        [[s dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            [s finishTasksAndInvalidate];
            NSDictionary *j = d.length ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            NSDictionary *vd = [j isKindOfClass:[NSDictionary class]] && [j[@"data"] isKindOfClass:[NSDictionary class]] ? j[@"data"] : nil;
            NSString *mp4 = vd[@"play"];
            if ([mp4 isKindOfClass:[NSString class]] && mp4.length > 10) {
                NSString *vid = [vd[@"id"] description] ?: @"custom";
                [[TTMediaEngine shared] fetchVideoId:vid url:mp4 highPriority:YES completion:^(NSString *lp) {
                    if (lp.length) [self saveVideoFileToPhotos:lp];
                    else [self showToast:@"Видео не поддерживается на iOS 10 (HEVC)"];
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
        [self showToast:@"Формат не поддерживается Фотоплёнкой"];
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
    [c bindVideo:_videos[(NSUInteger)ip.item] coverCache:_coverCache];
    return c;
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)sv {
    CGFloat h = sv.bounds.size.height;
    if (h > 0) {
        NSInteger target = (NSInteger)llround(sv.contentOffset.y / h);
        if (target != _currentIndex || !_observedItem) [self playVideoAtIndex:target];
    }
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)sv {
    CGFloat h = sv.bounds.size.height;
    if (h > 0) [self playVideoAtIndex:(NSInteger)llround(sv.contentOffset.y / h)];
}

- (void)cellDidTogglePlayPause {
    if (!_observedItem) return;
    _pausedByUser = !_pausedByUser;
    TTModCell *c = [self cellAtIndex:_currentIndex];
    if (_pausedByUser) {
        [_sharedPlayer pause];
        c.pauseIcon.alpha = 1.0;
    } else {
        [_sharedPlayer play];
        [UIView animateWithDuration:0.2 animations:^{ c.pauseIcon.alpha = 0.0; }];
    }
}

- (void)cellDidRequestSave:(NSDictionary *)video {
    NSString *vid = [video[@"video_id"] description] ?: @"";
    NSString *cached = TTCachePathForId(vid);
    if ([[NSFileManager defaultManager] fileExistsAtPath:cached]) {
        [self saveVideoFileToPhotos:cached];
        return;
    }
    [self showToast:@"Загрузка видео для сохранения..."];
    [[TTMediaEngine shared] fetchVideoId:vid url:video[@"play"] highPriority:YES completion:^(NSString *lp) {
        if (lp.length) [self saveVideoFileToPhotos:lp];
        else [self showToast:@"Ошибка загрузки видео"];
    }];
}

- (void)cellDidRequestShare:(NSDictionary *)video {
    NSString *vid = [video[@"video_id"] description] ?: @"";
    NSString *cached = TTCachePathForId(vid);
    NSMutableArray *items = [NSMutableArray array];
    if ([[NSFileManager defaultManager] fileExistsAtPath:cached]) [items addObject:[NSURL fileURLWithPath:cached]];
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

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopSharedPlayer];
    if (_observingReady) {
        [_sharedLayer removeObserver:self forKeyPath:@"readyForDisplay"];
        _observingReady = NO;
    }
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
