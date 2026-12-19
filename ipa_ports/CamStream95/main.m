// CamStream '95 — Wi-Fi IP Security Camera & PC Webcam (MJPEG HTTP Server) for iOS 10.0 - 12.5.8
// Stream live video from iPhone 5s to any PC/Android browser, OBS Studio, or VLC over local Wi-Fi.
// Zero cloud servers, zero cables, hardware AVFoundation capture + stealth battery-save screen mode.

#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreVideo/CoreVideo.h>
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>
#import <sys/socket.h>
#import <sys/time.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <pthread.h>
#import <signal.h>
#import <unistd.h>
#import <string.h>

static UIColor *CSBg(void)        { return [UIColor colorWithRed:0.06 green:0.10 blue:0.08 alpha:1.0]; }
static UIColor *CSCard(void)      { return [UIColor colorWithRed:0.10 green:0.17 blue:0.13 alpha:0.94]; }
static UIColor *CSMint(void)      { return [UIColor colorWithRed:0.18 green:0.80 blue:0.46 alpha:1.0]; }
static UIColor *CSRed(void)       { return [UIColor colorWithRed:0.90 green:0.25 blue:0.27 alpha:1.0]; }
static UIColor *CSBorder(void)    { return [UIColor colorWithRed:0.24 green:0.48 blue:0.35 alpha:0.75]; }

static NSString *CSLocalWiFiIP(void) {
    NSString *wifiIP = nil;
    NSString *fallbackIP = nil;
    struct ifaddrs *addrs = NULL;
    if (getifaddrs(&addrs) == 0 && addrs) {
        for (struct ifaddrs *cur = addrs; cur != NULL; cur = cur->ifa_next) {
            if (!cur->ifa_addr || cur->ifa_addr->sa_family != AF_INET) continue;
            NSString *name = [NSString stringWithUTF8String:cur->ifa_name];
            char buf[INET_ADDRSTRLEN] = {0};
            struct sockaddr_in *sin = (struct sockaddr_in *)cur->ifa_addr;
            if (!inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf))) continue;
            NSString *ip = [NSString stringWithUTF8String:buf];
            if ([ip hasPrefix:@"127."] || [ip hasPrefix:@"169.254."]) continue;
            if ([name isEqualToString:@"en0"]) {
                wifiIP = ip;
                break;
            } else if ([name hasPrefix:@"bridge"] || [name hasPrefix:@"en"]) {
                if (!fallbackIP) fallbackIP = ip;
            }
        }
        freeifaddrs(addrs);
    }
    return wifiIP ?: fallbackIP;
}

static BOOL CSSendAll(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = send(fd, p + sent, len - sent, 0);
        if (n <= 0) return NO;
        sent += (size_t)n;
    }
    return YES;
}

#pragma mark - Built-in Multi-Client MJPEG HTTP Server

@protocol CSMJPEGServerDelegate <NSObject>
- (void)serverRequestedCameraFlip;
- (void)serverRequestedTorchToggle;
- (void)serverViewerCountChanged:(NSInteger)count;
@end

@interface CSMJPEGServer : NSObject
@property (nonatomic, weak) id<CSMJPEGServerDelegate> delegate;
@property (nonatomic, assign, readonly) uint16_t port;
@property (nonatomic, assign, readonly) BOOL running;
@property (nonatomic, assign, readonly) NSInteger viewerCount;
- (BOOL)startOnPreferredPort:(uint16_t)preferredPort;
- (void)stop;
- (void)pushJPEGFrame:(NSData *)jpegData;
@end

@implementation CSMJPEGServer {
    int _listenFD;
    BOOL _running;
    uint16_t _port;
    NSInteger _viewers;
    pthread_mutex_t _lock;
    pthread_cond_t _cond;
    NSData *_latestJPEG;
    uint64_t _frameSeq;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _listenFD = -1;
        pthread_mutex_init(&_lock, NULL);
        pthread_cond_init(&_cond, NULL);
    }
    return self;
}

- (void)dealloc {
    [self stop];
    pthread_mutex_destroy(&_lock);
    pthread_cond_destroy(&_cond);
}

- (BOOL)running { return _running; }
- (uint16_t)port { return _port; }
- (NSInteger)viewerCount {
    pthread_mutex_lock(&_lock);
    NSInteger v = _viewers;
    pthread_mutex_unlock(&_lock);
    return v;
}

- (void)pushJPEGFrame:(NSData *)jpegData {
    if (!jpegData.length) return;
    pthread_mutex_lock(&_lock);
    _latestJPEG = jpegData;
    _frameSeq++;
    pthread_cond_broadcast(&_cond);
    pthread_mutex_unlock(&_lock);
}

- (BOOL)startOnPreferredPort:(uint16_t)preferredPort {
    if (_running) return YES;
    signal(SIGPIPE, SIG_IGN);

    int fd = -1;
    uint16_t boundPort = 0;
    for (uint16_t p = preferredPort; p < preferredPort + 10; p++) {
        int s = socket(AF_INET, SOCK_STREAM, 0);
        if (s < 0) continue;
        int yes = 1;
        setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
        struct sockaddr_in addr;
        memset(&addr, 0, sizeof(addr));
        addr.sin_len = sizeof(addr);
        addr.sin_family = AF_INET;
        addr.sin_port = htons(p);
        addr.sin_addr.s_addr = htonl(INADDR_ANY);
        if (bind(s, (struct sockaddr *)&addr, sizeof(addr)) == 0 && listen(s, 8) == 0) {
            fd = s;
            boundPort = p;
            break;
        }
        close(s);
    }
    if (fd < 0) return NO;

    _listenFD = fd;
    _port = boundPort;
    _running = YES;

    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [weakSelf acceptLoop];
    });
    return YES;
}

- (void)stop {
    if (!_running) return;
    _running = NO;
    if (_listenFD >= 0) {
        shutdown(_listenFD, SHUT_RDWR);
        close(_listenFD);
        _listenFD = -1;
    }
    pthread_mutex_lock(&_lock);
    pthread_cond_broadcast(&_cond);
    pthread_mutex_unlock(&_lock);
}

- (void)acceptLoop {
    while (_running && _listenFD >= 0) {
        struct sockaddr_in cli;
        socklen_t clen = sizeof(cli);
        int cfd = accept(_listenFD, (struct sockaddr *)&cli, &clen);
        if (cfd < 0) {
            if (!_running) break;
            usleep(50000);
            continue;
        }
        int yes = 1;
        setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));
        struct timeval tv;
        tv.tv_sec = 8;
        tv.tv_usec = 0;
        setsockopt(cfd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
        setsockopt(cfd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));

        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [weakSelf handleClientFD:cfd];
        });
    }
}

- (void)changeViewersBy:(NSInteger)delta {
    pthread_mutex_lock(&_lock);
    _viewers = MAX(0, _viewers + delta);
    NSInteger v = _viewers;
    pthread_mutex_unlock(&_lock);
    id<CSMJPEGServerDelegate> del = self.delegate;
    if (del) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [del serverViewerCountChanged:v];
        });
    }
}

- (void)handleClientFD:(int)cfd {
    @autoreleasepool {
        char reqBuf[2048];
        ssize_t rlen = recv(cfd, reqBuf, sizeof(reqBuf) - 1, 0);
        if (rlen <= 0) { close(cfd); return; }
        reqBuf[rlen] = '\0';

        NSString *reqStr = [NSString stringWithUTF8String:reqBuf] ?: @"";
        NSString *firstLine = [[reqStr componentsSeparatedByString:@"\r\n"] firstObject] ?: @"";
        NSArray<NSString *> *parts = [firstLine componentsSeparatedByString:@" "];
        NSString *path = (parts.count >= 2) ? parts[1] : @"/";

        if ([path hasPrefix:@"/stream"]) {
            [self serveMJPEGStreamFD:cfd];
        } else if ([path hasPrefix:@"/shot.jpg"]) {
            NSData *frame = nil;
            pthread_mutex_lock(&_lock);
            frame = _latestJPEG;
            pthread_mutex_unlock(&_lock);
            if (frame.length > 0) {
                NSString *hdr = [NSString stringWithFormat:
                    @"HTTP/1.1 200 OK\r\n"
                    @"Content-Type: image/jpeg\r\n"
                    @"Content-Length: %lu\r\n"
                    @"Cache-Control: no-cache, no-store\r\n"
                    @"Connection: close\r\n\r\n", (unsigned long)frame.length];
                NSData *hd = [hdr dataUsingEncoding:NSUTF8StringEncoding];
                if (CSSendAll(cfd, hd.bytes, hd.length)) {
                    CSSendAll(cfd, frame.bytes, frame.length);
                }
            } else {
                const char *nf = "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                CSSendAll(cfd, nf, strlen(nf));
            }
            close(cfd);
        } else if ([path hasPrefix:@"/api/flip"]) {
            id<CSMJPEGServerDelegate> del = self.delegate;
            if (del) dispatch_async(dispatch_get_main_queue(), ^{ [del serverRequestedCameraFlip]; });
            const char *ok = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK";
            CSSendAll(cfd, ok, strlen(ok));
            close(cfd);
        } else if ([path hasPrefix:@"/api/torch"]) {
            id<CSMJPEGServerDelegate> del = self.delegate;
            if (del) dispatch_async(dispatch_get_main_queue(), ^{ [del serverRequestedTorchToggle]; });
            const char *ok = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK";
            CSSendAll(cfd, ok, strlen(ok));
            close(cfd);
        } else {
            // Serve sleek live web viewer dashboard (works in any PC/phone browser + OBS)
            NSString *html =
                @"<!DOCTYPE html><html lang='ru'><head><meta charset='utf-8'/>"
                @"<meta name='viewport' content='width=device-width,initial-scale=1'/>"
                @"<title>CamStream '95 — iPhone Live Cam</title>"
                @"<style>"
                @"body{margin:0;background:#0b130f;color:#e6fff0;font-family:-apple-system,Segoe UI,sans-serif;text-align:center}"
                @".bar{background:#12241b;border-bottom:1px solid #2b6e49;padding:12px 14px;display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:8px}"
                @".logo{font-weight:700;font-size:16px;color:#3ae082}"
                @".btns{display:flex;gap:8px;flex-wrap:wrap}"
                @"button,a.btn{background:#1b8f4e;color:#fff;border:1px solid #41d17d;border-radius:8px;padding:7px 12px;font-weight:600;font-size:13px;cursor:pointer;text-decoration:none}"
                @"button:hover,a.btn:hover{background:#23ad60}"
                @".stage{padding:14px;display:flex;justify-content:center}"
                @"img#cam{max-width:100%;max-height:80vh;border-radius:12px;border:2px solid #2b6e49;box-shadow:0 8px 30px rgba(0,0,0,.6);background:#000}"
                @".hint{font-size:12px;color:#8bbca0;padding:0 12px 16px}"
                @"code{background:#152c20;padding:2px 6px;border-radius:5px;color:#6cf0a3}"
                @"</style></head><body>"
                @"<div class='bar'><div class='logo'>📹 CAMSTREAM '95 · LIVE</div>"
                @"<div class='btns'>"
                @"<button onclick=\"fetch('/api/flip')\">🔄 Камера</button>"
                @"<button onclick=\"fetch('/api/torch')\">🔦 Фонарик</button>"
                @"<a class='btn' href='/shot.jpg' download='camstream_shot.jpg'>📸 Снимок</a>"
                @"</div></div>"
                @"<div class='stage'><img id='cam' src='/stream' alt='Live Stream'/></div>"
                @"<div class='hint'>Для OBS Studio / VLC используйте прямую ссылку: <code>/stream</code> · Фото: <code>/shot.jpg</code></div>"
                @"</body></html>";
            NSData *body = [html dataUsingEncoding:NSUTF8StringEncoding];
            NSString *hdr = [NSString stringWithFormat:
                @"HTTP/1.1 200 OK\r\n"
                @"Content-Type: text/html; charset=utf-8\r\n"
                @"Content-Length: %lu\r\n"
                @"Cache-Control: no-cache\r\n"
                @"Connection: close\r\n\r\n", (unsigned long)body.length];
            NSData *hd = [hdr dataUsingEncoding:NSUTF8StringEncoding];
            if (CSSendAll(cfd, hd.bytes, hd.length)) {
                CSSendAll(cfd, body.bytes, body.length);
            }
            close(cfd);
        }
    }
}

- (void)serveMJPEGStreamFD:(int)cfd {
    const char *hdr =
        "HTTP/1.1 200 OK\r\n"
        "Content-Type: multipart/x-mixed-replace; boundary=mjpeg95\r\n"
        "Cache-Control: no-cache, no-store, must-revalidate\r\n"
        "Pragma: no-cache\r\n"
        "Connection: close\r\n\r\n";
    if (!CSSendAll(cfd, hdr, strlen(hdr))) {
        close(cfd);
        return;
    }

    [self changeViewersBy:1];
    uint64_t lastSent = 0;

    while (_running) {
        NSData *frame = nil;
        pthread_mutex_lock(&_lock);
        while (_running && (_frameSeq == lastSent || !_latestJPEG)) {
            struct timeval tv;
            gettimeofday(&tv, NULL);
            struct timespec ts;
            ts.tv_sec = tv.tv_sec + 1;
            ts.tv_nsec = tv.tv_usec * 1000;
            pthread_cond_timedwait(&_cond, &_lock, &ts);
        }
        if (_running && _latestJPEG && _frameSeq != lastSent) {
            frame = _latestJPEG;
            lastSent = _frameSeq;
        }
        pthread_mutex_unlock(&_lock);

        if (!_running) break;
        if (!frame.length) continue;

        @autoreleasepool {
            char partHdr[160];
            int n = snprintf(partHdr, sizeof(partHdr),
                "--mjpeg95\r\nContent-Type: image/jpeg\r\nContent-Length: %lu\r\n\r\n",
                (unsigned long)frame.length);
            if (!CSSendAll(cfd, partHdr, (size_t)n) ||
                !CSSendAll(cfd, frame.bytes, frame.length) ||
                !CSSendAll(cfd, "\r\n", 2)) {
                break;
            }
        }
    }

    close(cfd);
    [self changeViewersBy:-1];
}

@end

#pragma mark - Main CamStream '95 ViewController

@interface CamStream95VC : UIViewController <AVCaptureVideoDataOutputSampleBufferDelegate, CSMJPEGServerDelegate>
@end

@implementation CamStream95VC {
    AVCaptureSession *_session;
    AVCaptureDevice *_currentDevice;
    AVCaptureDeviceInput *_videoInput;
    AVCaptureVideoDataOutput *_videoOutput;
    AVCaptureVideoPreviewLayer *_previewLayer;
    dispatch_queue_t _sessionQueue;
    dispatch_queue_t _encodeQueue;

    CSMJPEGServer *_server;
    BOOL _streaming;
    BOOL _usingFront;
    BOOL _torchOn;
    BOOL _hdMode;
    BOOL _stealthDim;
    float _jpegQuality;
    double _targetInterval;
    CFTimeInterval _lastFrameTS;
    NSInteger _fpsCounter;
    CFTimeInterval _fpsWindowTS;
    CGFloat _savedBrightness;

    UIView *_previewHost;
    UIView *_topCard;
    UILabel *_titleLabel;
    UILabel *_liveDot;
    UILabel *_urlLabel;
    UILabel *_statsLabel;
    UIButton *_copyBtn;

    UIView *_ctrlCard;
    UIButton *_startStopBtn;
    UIButton *_flipBtn;
    UIButton *_torchBtn;
    UIButton *_resBtn;
    UIButton *_qualBtn;
    UIButton *_stealthBtn;

    UIView *_stealthOverlay;
    UILabel *_stealthInfo;
    UILabel *_permLabel;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = CSBg();
    [[UIApplication sharedApplication] setIdleTimerDisabled:YES];
    [[UIDevice currentDevice] setBatteryMonitoringEnabled:YES];

    _sessionQueue = dispatch_queue_create("com.cocxace.camstream95.session", DISPATCH_QUEUE_SERIAL);
    _encodeQueue  = dispatch_queue_create("com.cocxace.camstream95.encode", DISPATCH_QUEUE_SERIAL);
    _server = [[CSMJPEGServer alloc] init];
    _server.delegate = self;

    _usingFront = NO;
    _torchOn = NO;
    _hdMode = NO; // Default 640x480: super crisp, fast over Wi-Fi, runs ice-cool on A7
    _jpegQuality = 0.65f;
    _targetInterval = 1.0 / 15.0; // 15 FPS default (smooth webcam/CCTV without overheating)
    _fpsWindowTS = CACurrentMediaTime();

    [self buildUI];
    [self requestCameraAndStart];
}

- (void)dealloc {
    [_server stop];
    [[UIApplication sharedApplication] setIdleTimerDisabled:NO];
}

- (UIButton *)makePill:(NSString *)title bg:(UIColor *)bg sel:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.backgroundColor = bg;
    b.layer.cornerRadius = 10.0;
    b.layer.borderWidth = 1.0;
    b.layer.borderColor = CSBorder().CGColor;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.72;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)buildUI {
    _previewHost = [[UIView alloc] init];
    _previewHost.backgroundColor = [UIColor blackColor];
    _previewHost.layer.cornerRadius = 14.0;
    _previewHost.layer.borderWidth = 1.2;
    _previewHost.layer.borderColor = CSBorder().CGColor;
    _previewHost.clipsToBounds = YES;
    [self.view addSubview:_previewHost];

    _permLabel = [[UILabel alloc] init];
    _permLabel.font = [UIFont boldSystemFontOfSize:13.0];
    _permLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    _permLabel.textAlignment = NSTextAlignmentCenter;
    _permLabel.numberOfLines = 0;
    _permLabel.text = @"Инициализация камеры...";
    [_previewHost addSubview:_permLabel];

    // Top status & IP address card
    _topCard = [[UIView alloc] init];
    _topCard.backgroundColor = CSCard();
    _topCard.layer.cornerRadius = 14.0;
    _topCard.layer.borderWidth = 1.2;
    _topCard.layer.borderColor = CSBorder().CGColor;
    [self.view addSubview:_topCard];

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
    _titleLabel.textColor = CSMint();
    _titleLabel.text = @"📹 CAMSTREAM '95 · IP КАМЕРА";
    [_topCard addSubview:_titleLabel];

    _liveDot = [[UILabel alloc] init];
    _liveDot.font = [UIFont boldSystemFontOfSize:10.0];
    _liveDot.textColor = [UIColor whiteColor];
    _liveDot.backgroundColor = [UIColor colorWithWhite:0.30 alpha:1.0];
    _liveDot.textAlignment = NSTextAlignmentCenter;
    _liveDot.layer.cornerRadius = 8.0;
    _liveDot.clipsToBounds = YES;
    _liveDot.text = @"ОФЛАЙН";
    [_topCard addSubview:_liveDot];

    _urlLabel = [[UILabel alloc] init];
    _urlLabel.font = [UIFont fontWithName:@"Menlo-Bold" size:13.5] ?: [UIFont boldSystemFontOfSize:13.5];
    _urlLabel.textColor = [UIColor whiteColor];
    _urlLabel.adjustsFontSizeToFitWidth = YES;
    _urlLabel.minimumScaleFactor = 0.72;
    _urlLabel.text = @"Подключитесь к Wi-Fi и нажмите СТАРТ";
    [_topCard addSubview:_urlLabel];

    _copyBtn = [self makePill:@"📋" bg:[UIColor colorWithRed:0.14 green:0.35 blue:0.24 alpha:1.0] sel:@selector(copyURLTapped)];
    [_topCard addSubview:_copyBtn];

    _statsLabel = [[UILabel alloc] init];
    _statsLabel.font = [UIFont fontWithName:@"Menlo" size:10.0] ?: [UIFont systemFontOfSize:10.0];
    _statsLabel.textColor = [UIColor colorWithRed:0.65 green:0.88 blue:0.74 alpha:1.0];
    _statsLabel.text = @"Зрители: 0 · 0 FPS · OBS/VLC: /stream";
    [_topCard addSubview:_statsLabel];

    // Bottom control panel
    _ctrlCard = [[UIView alloc] init];
    _ctrlCard.backgroundColor = CSCard();
    _ctrlCard.layer.cornerRadius = 14.0;
    _ctrlCard.layer.borderWidth = 1.2;
    _ctrlCard.layer.borderColor = CSBorder().CGColor;
    [self.view addSubview:_ctrlCard];

    _startStopBtn = [self makePill:@"▶ ЗАПУСТИТЬ ЭФИР (WI-FI)" bg:[UIColor colorWithRed:0.12 green:0.62 blue:0.35 alpha:1.0] sel:@selector(toggleStreamTapped)];
    _startStopBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [_ctrlCard addSubview:_startStopBtn];

    _flipBtn    = [self makePill:@"🔄 Камера" bg:[UIColor colorWithRed:0.14 green:0.25 blue:0.20 alpha:1.0] sel:@selector(flipCameraTapped)];
    _torchBtn   = [self makePill:@"🔦 Свет"   bg:[UIColor colorWithRed:0.14 green:0.25 blue:0.20 alpha:1.0] sel:@selector(toggleTorchTapped)];
    _resBtn     = [self makePill:@"480p"     bg:[UIColor colorWithRed:0.14 green:0.25 blue:0.20 alpha:1.0] sel:@selector(toggleResTapped)];
    _qualBtn    = [self makePill:@"15 FPS"   bg:[UIColor colorWithRed:0.14 green:0.25 blue:0.20 alpha:1.0] sel:@selector(cycleFPSTapped)];
    _stealthBtn = [self makePill:@"🌙 Скрытый экран (Эко)" bg:[UIColor colorWithRed:0.12 green:0.20 blue:0.28 alpha:1.0] sel:@selector(enterStealthMode)];

    [_ctrlCard addSubview:_flipBtn];
    [_ctrlCard addSubview:_torchBtn];
    [_ctrlCard addSubview:_resBtn];
    [_ctrlCard addSubview:_qualBtn];
    [_ctrlCard addSubview:_stealthBtn];

    // Stealth black overlay for CCTV / baby monitor overnight use
    _stealthOverlay = [[UIView alloc] init];
    _stealthOverlay.backgroundColor = [UIColor blackColor];
    _stealthOverlay.hidden = YES;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(exitStealthMode)];
    [_stealthOverlay addGestureRecognizer:tap];
    [self.view addSubview:_stealthOverlay];

    _stealthInfo = [[UILabel alloc] init];
    _stealthInfo.font = [UIFont fontWithName:@"Menlo" size:11.0] ?: [UIFont systemFontOfSize:11.0];
    _stealthInfo.textColor = [UIColor colorWithRed:0.16 green:0.46 blue:0.28 alpha:0.65];
    _stealthInfo.textAlignment = NSTextAlignmentCenter;
    _stealthInfo.numberOfLines = 0;
    _stealthInfo.text = @"● ЭФИР ИДЁТ В ФОНЕ\nКоснитесь экрана, чтобы вернуть интерфейс";
    [_stealthOverlay addSubview:_stealthInfo];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    CGFloat top = 22.0, bot = 8.0;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wpartial-availability"
    if ([self.view respondsToSelector:NSSelectorFromString(@"safeAreaInsets")]) {
        top = MAX(22.0, self.view.safeAreaInsets.top + 2.0);
        bot = MAX(8.0, self.view.safeAreaInsets.bottom + 4.0);
    }
#pragma clang diagnostic pop

    CGFloat pad = 10.0;
    CGFloat cw = W - pad * 2.0;

    _topCard.frame = CGRectMake(pad, top, cw, 82.0);
    _titleLabel.frame = CGRectMake(10, 7, cw - 82, 18);
    _liveDot.frame = CGRectMake(cw - 68, 7, 58, 18);
    _urlLabel.frame = CGRectMake(10, 31, cw - 54, 24);
    _copyBtn.frame = CGRectMake(cw - 40, 29, 30, 26);
    _statsLabel.frame = CGRectMake(10, 60, cw - 20, 15);

    CGFloat ctrlH = 136.0;
    _ctrlCard.frame = CGRectMake(pad, H - bot - ctrlH, cw, ctrlH);
    _startStopBtn.frame = CGRectMake(10, 10, cw - 20, 38);

    CGFloat gap = 6.0;
    CGFloat bw = floor((cw - 20.0 - gap * 3.0) / 4.0);
    _flipBtn.frame  = CGRectMake(10, 56, bw, 32);
    _torchBtn.frame = CGRectMake(10 + (bw + gap) * 1, 56, bw, 32);
    _resBtn.frame   = CGRectMake(10 + (bw + gap) * 2, 56, bw, 32);
    _qualBtn.frame  = CGRectMake(10 + (bw + gap) * 3, 56, bw, 32);
    _stealthBtn.frame = CGRectMake(10, 95, cw - 20, 32);

    CGFloat py = CGRectGetMaxY(_topCard.frame) + 8.0;
    CGFloat ph = MAX(100.0, CGRectGetMinY(_ctrlCard.frame) - py - 8.0);
    _previewHost.frame = CGRectMake(pad, py, cw, ph);
    _permLabel.frame = CGRectInset(_previewHost.bounds, 16, 16);
    _previewLayer.frame = _previewHost.bounds;

    _stealthOverlay.frame = self.view.bounds;
    _stealthInfo.frame = CGRectMake(20, (H - 80) / 2.0, W - 40, 80);
}

#pragma mark - Camera Setup

- (void)requestCameraAndStart {
    AVAuthorizationStatus st = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (st == AVAuthorizationStatusAuthorized) {
        [self setupCaptureSession];
    } else if (st == AVAuthorizationStatusNotDetermined) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (granted) [self setupCaptureSession];
                else self->_permLabel.text = @"Нет доступа к камере.\nРазрешите в Настройках → CamStream 95.";
            });
        }];
    } else {
        _permLabel.text = @"Доступ к камере отключён.\nОткройте Настройки → CamStream 95.";
    }
}

- (AVCaptureDevice *)cameraForPosition:(AVCaptureDevicePosition)pos {
    NSArray<AVCaptureDevice *> *devs = [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo];
    for (AVCaptureDevice *d in devs) {
        if (d.position == pos) return d;
    }
    return devs.firstObject;
}

- (void)setupCaptureSession {
    dispatch_async(_sessionQueue, ^{
        AVCaptureSession *sess = [[AVCaptureSession alloc] init];
        sess.sessionPreset = self->_hdMode ? AVCaptureSessionPreset1280x720 : AVCaptureSessionPreset640x480;

        AVCaptureDevice *dev = [self cameraForPosition:(self->_usingFront ? AVCaptureDevicePositionFront : AVCaptureDevicePositionBack)];
        NSError *err = nil;
        AVCaptureDeviceInput *inp = [AVCaptureDeviceInput deviceInputWithDevice:dev error:&err];
        if (!inp || ![sess canAddInput:inp]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_permLabel.text = @"Не удалось открыть камеру.";
            });
            return;
        }
        [sess addInput:inp];

        AVCaptureVideoDataOutput *outp = [[AVCaptureVideoDataOutput alloc] init];
        outp.alwaysDiscardsLateVideoFrames = YES;
        outp.videoSettings = @{ (id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_32BGRA) };
        [outp setSampleBufferDelegate:self queue:self->_encodeQueue];
        if ([sess canAddOutput:outp]) [sess addOutput:outp];

        AVCaptureConnection *conn = [outp connectionWithMediaType:AVMediaTypeVideo];
        if (conn.isVideoOrientationSupported) conn.videoOrientation = AVCaptureVideoOrientationPortrait;

        self->_session = sess;
        self->_currentDevice = dev;
        self->_videoInput = inp;
        self->_videoOutput = outp;

        [sess startRunning];

        dispatch_async(dispatch_get_main_queue(), ^{
            self->_permLabel.hidden = YES;
            AVCaptureVideoPreviewLayer *pl = [AVCaptureVideoPreviewLayer layerWithSession:sess];
            pl.videoGravity = AVLayerVideoGravityResizeAspectFill;
            pl.frame = self->_previewHost.bounds;
            [self->_previewHost.layer insertSublayer:pl atIndex:0];
            self->_previewLayer = pl;
            // Auto-start Wi-Fi server immediately so user gets link in 1 second!
            [self startStreaming];
        });
    });
}

#pragma mark - Streaming & Controls

- (void)startStreaming {
    if (_streaming) return;
    if ([_server startOnPreferredPort:8080]) {
        _streaming = YES;
        [self updateHeaderStatusWithFPS:0];
    } else {
        _urlLabel.text = @"Ошибка запуска порта 8080";
    }
}

- (void)stopStreaming {
    if (!_streaming) return;
    [_server stop];
    _streaming = NO;
    [self updateHeaderStatusWithFPS:0];
}

- (void)updateHeaderStatusWithFPS:(NSInteger)fps {
    NSString *ip = CSLocalWiFiIP();
    int bat = (int)lroundf([UIDevice currentDevice].batteryLevel * 100.0f);
    NSString *batStr = (bat >= 0) ? [NSString stringWithFormat:@" · 🔋%d%%", bat] : @"";

    if (_streaming) {
        _liveDot.text = @"● LIVE";
        _liveDot.backgroundColor = CSRed();
        [_startStopBtn setTitle:@"■ ОСТАНОВИТЬ ЭФИР" forState:UIControlStateNormal];
        _startStopBtn.backgroundColor = CSRed();
        if (ip.length) {
            _urlLabel.text = [NSString stringWithFormat:@"http://%@:%u", ip, _server.port];
        } else {
            _urlLabel.text = [NSString stringWithFormat:@"Нет Wi-Fi (порт :%u)", _server.port];
        }
        _statsLabel.text = [NSString stringWithFormat:@"Зрители: %ld · %ld FPS · %@%@",
                            (long)_server.viewerCount, (long)fps, _hdMode ? @"720p" : @"480p", batStr];
        _stealthInfo.text = [NSString stringWithFormat:@"● ЭФИР ИДЁТ (%@)\nЗрители: %ld · %ld FPS%@\n\nКоснитесь экрана для выхода",
                             ip.length ? [NSString stringWithFormat:@"http://%@:%u", ip, _server.port] : @"Wi-Fi",
                             (long)_server.viewerCount, (long)fps, batStr];
    } else {
        _liveDot.text = @"ПАУЗА";
        _liveDot.backgroundColor = [UIColor colorWithWhite:0.32 alpha:1.0];
        [_startStopBtn setTitle:@"▶ ЗАПУСТИТЬ ЭФИР (WI-FI)" forState:UIControlStateNormal];
        _startStopBtn.backgroundColor = [UIColor colorWithRed:0.12 green:0.62 blue:0.35 alpha:1.0];
        _urlLabel.text = ip.length
            ? [NSString stringWithFormat:@"Готово · http://%@:8080", ip]
            : @"Подключитесь к Wi-Fi для трансляции";
        _statsLabel.text = [NSString stringWithFormat:@"Эфир остановлен · OBS/VLC: /stream%@", batStr];
    }
}

- (void)toggleStreamTapped {
    if (_streaming) [self stopStreaming];
    else [self startStreaming];
}

- (void)copyURLTapped {
    NSString *ip = CSLocalWiFiIP();
    NSString *u = ip.length
        ? [NSString stringWithFormat:@"http://%@:%u", ip, _server.port ?: 8080]
        : @"http://192.168.1.1:8080";
    [UIPasteboard generalPasteboard].string = u;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Ссылка скопирована"
                                                               message:[NSString stringWithFormat:@"Откройте на ПК или телефоне в той же Wi-Fi сети:\n\n%@\n\nПрямой поток для OBS / VLC:\n%@/stream", u, u]
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)flipCameraTapped {
    _usingFront = !_usingFront;
    _torchOn = NO;
    dispatch_async(_sessionQueue, ^{
        if (!self->_session) return;
        AVCaptureDevice *newDev = [self cameraForPosition:(self->_usingFront ? AVCaptureDevicePositionFront : AVCaptureDevicePositionBack)];
        AVCaptureDeviceInput *newIn = [AVCaptureDeviceInput deviceInputWithDevice:newDev error:nil];
        if (!newIn) return;
        [self->_session beginConfiguration];
        if (self->_videoInput) [self->_session removeInput:self->_videoInput];
        if ([self->_session canAddInput:newIn]) {
            [self->_session addInput:newIn];
            self->_videoInput = newIn;
            self->_currentDevice = newDev;
        }
        AVCaptureConnection *conn = [self->_videoOutput connectionWithMediaType:AVMediaTypeVideo];
        if (conn.isVideoOrientationSupported) conn.videoOrientation = AVCaptureVideoOrientationPortrait;
        if (conn.isVideoMirroringSupported) conn.videoMirrored = self->_usingFront;
        [self->_session commitConfiguration];
    });
}

- (void)toggleTorchTapped {
    dispatch_async(_sessionQueue, ^{
        AVCaptureDevice *d = self->_currentDevice;
        if (!d || ![d hasTorch] || ![d isTorchAvailable]) return;
        if ([d lockForConfiguration:nil]) {
            self->_torchOn = !self->_torchOn;
            d.torchMode = self->_torchOn ? AVCaptureTorchModeOn : AVCaptureTorchModeOff;
            [d unlockForConfiguration];
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_torchBtn.backgroundColor = self->_torchOn
                    ? [UIColor colorWithRed:0.75 green:0.55 blue:0.10 alpha:1.0]
                    : [UIColor colorWithRed:0.14 green:0.25 blue:0.20 alpha:1.0];
            });
        }
    });
}

- (void)toggleResTapped {
    _hdMode = !_hdMode;
    [_resBtn setTitle:(_hdMode ? @"720p" : @"480p") forState:UIControlStateNormal];
    dispatch_async(_sessionQueue, ^{
        if (!self->_session) return;
        NSString *preset = self->_hdMode ? AVCaptureSessionPreset1280x720 : AVCaptureSessionPreset640x480;
        if ([self->_session canSetSessionPreset:preset]) {
            [self->_session beginConfiguration];
            self->_session.sessionPreset = preset;
            [self->_session commitConfiguration];
        }
    });
}

- (void)cycleFPSTapped {
    if (_targetInterval > 0.085) { // 10 -> 15
        _targetInterval = 1.0 / 15.0;
        _jpegQuality = 0.65f;
        [_qualBtn setTitle:@"15 FPS" forState:UIControlStateNormal];
    } else if (_targetInterval > 0.055) { // 15 -> 24
        _targetInterval = 1.0 / 24.0;
        _jpegQuality = 0.56f;
        [_qualBtn setTitle:@"24 FPS" forState:UIControlStateNormal];
    } else { // 24 -> 10 (CCTV eco)
        _targetInterval = 1.0 / 10.0;
        _jpegQuality = 0.72f;
        [_qualBtn setTitle:@"10 FPS" forState:UIControlStateNormal];
    }
}

- (void)enterStealthMode {
    _stealthDim = YES;
    _savedBrightness = [UIScreen mainScreen].brightness;
    [UIScreen mainScreen].brightness = 0.02;
    _stealthOverlay.hidden = NO;
}

- (void)exitStealthMode {
    _stealthDim = NO;
    [UIScreen mainScreen].brightness = MAX(0.25, _savedBrightness);
    _stealthOverlay.hidden = YES;
}

#pragma mark - CSMJPEGServerDelegate

- (void)serverRequestedCameraFlip { [self flipCameraTapped]; }
- (void)serverRequestedTorchToggle { [self toggleTorchTapped]; }
- (void)serverViewerCountChanged:(NSInteger)count {
    [self updateHeaderStatusWithFPS:_fpsCounter];
}

#pragma mark - AVCaptureVideoDataOutputSampleBufferDelegate

- (void)captureOutput:(AVCaptureOutput *)output
didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer
       fromConnection:(AVCaptureConnection *)connection {
    if (!_streaming) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - _lastFrameTS < _targetInterval) return;
    _lastFrameTS = now;

    // Encode only when at least 1 viewer is connected OR every 0.8s so /shot.jpg is always fresh while saving battery/CPU!
    BOOL hasViewers = (_server.viewerCount > 0);
    static CFTimeInterval lastSnapTS = 0;
    if (!hasViewers && (now - lastSnapTS < 0.8)) return;
    lastSnapTS = now;

    @autoreleasepool {
        CVImageBufferRef imgBuf = CMSampleBufferGetImageBuffer(sampleBuffer);
        if (!imgBuf) return;
        CVPixelBufferLockBaseAddress(imgBuf, kCVPixelBufferLock_ReadOnly);
        void *base = CVPixelBufferGetBaseAddress(imgBuf);
        size_t bpr = CVPixelBufferGetBytesPerRow(imgBuf);
        size_t w = CVPixelBufferGetWidth(imgBuf);
        size_t h = CVPixelBufferGetHeight(imgBuf);

        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(base, w, h, 8, bpr, cs,
                                                 kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
        CGImageRef cgImg = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
        CGContextRelease(ctx);
        CGColorSpaceRelease(cs);
        CVPixelBufferUnlockBaseAddress(imgBuf, kCVPixelBufferLock_ReadOnly);

        if (cgImg) {
            UIImage *ui = [UIImage imageWithCGImage:cgImg];
            CGImageRelease(cgImg);
            NSData *jpg = UIImageJPEGRepresentation(ui, _jpegQuality);
            if (jpg.length > 0) {
                [_server pushJPEGFrame:jpg];
            }
        }

        _fpsCounter++;
        if (now - _fpsWindowTS >= 1.0) {
            NSInteger curFPS = _fpsCounter;
            _fpsCounter = 0;
            _fpsWindowTS = now;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self updateHeaderStatusWithFPS:curFPS];
            });
        }
    }
}

@end

@interface CamStream95AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation CamStream95AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [CamStream95VC new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([CamStream95AppDelegate class]));
    }
}
