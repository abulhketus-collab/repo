// MintBox '95 — Retro 90s Green IPA Store for Legacy iPhones (iOS 10.3.3 - 12.5.8)
// Requires AppSync Unified for 1-click unsigned/legacy .ipa installation.
// Author: @cocxace

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreFoundation/CoreFoundation.h>
#import <time.h>
#import "MintBoxCatalog.h"
#import "MintBoxInstaller.h"
#import "MintBoxArt.h"
#import "../CocxaceLog.h"

#pragma mark - 90s Phosphor Green Palette & Retro Helpers

static UIColor *MBBgDark(void)      { return [UIColor colorWithRed:0.024 green:0.067 blue:0.039 alpha:1.0]; } // #06110A
static UIColor *MBPanel(void)       { return [UIColor colorWithRed:0.047 green:0.129 blue:0.078 alpha:1.0]; } // #0C2114
static UIColor *MBPanelHi(void)     { return [UIColor colorWithRed:0.075 green:0.196 blue:0.118 alpha:1.0]; } // #13321E
static UIColor *MBGreen(void)       { return [UIColor colorWithRed:0.224 green:1.000 blue:0.478 alpha:1.0]; } // #39FF7A
static UIColor *MBMintText(void)    { return [UIColor colorWithRed:0.780 green:1.000 blue:0.847 alpha:1.0]; } // #C7FFD8
static UIColor *MBMutedText(void)   { return [UIColor colorWithRed:0.431 green:0.749 blue:0.533 alpha:1.0]; } // #6EBF88
static UIColor *MBAmber(void)       { return [UIColor colorWithRed:1.000 green:0.820 blue:0.278 alpha:1.0]; } // #FFD147
static UIColor *MBDanger(void)      { return [UIColor colorWithRed:1.000 green:0.360 blue:0.360 alpha:1.0]; }
static UIColor *MBBorderDark(void)  { return [UIColor colorWithRed:0.012 green:0.035 blue:0.020 alpha:1.0]; }

static UIFont *MBMono(CGFloat size) {
    return [UIFont fontWithName:@"Menlo-Bold" size:size]
        ?: [UIFont fontWithName:@"CourierNewPS-BoldMT" size:size]
        ?: [UIFont boldSystemFontOfSize:size];
}

static UIFont *MBMonoReg(CGFloat size) {
    return [UIFont fontWithName:@"Menlo-Regular" size:size]
        ?: [UIFont fontWithName:@"CourierNewPSMT" size:size]
        ?: [UIFont systemFontOfSize:size];
}

static BOOL MBScanlinesEnabled(void) {
    CFTypeRef raw = CFPreferencesCopyAppValue(CFSTR("crtScanlines"), CFSTR("com.cocxace.mintbox"));
    BOOL on = YES;
    if (raw) {
        if (CFGetTypeID(raw) == CFBooleanGetTypeID()) on = CFBooleanGetValue((CFBooleanRef)raw);
        else if (CFGetTypeID(raw) == CFNumberGetTypeID()) {
            NSInteger n = 0; CFNumberGetValue((CFNumberRef)raw, kCFNumberNSIntegerType, &n); on = (n != 0);
        }
        CFRelease(raw);
    }
    return on;
}

// 90s Win95 / CRT chunky beveled container view
@interface MBRetroBox : UIView
@property (nonatomic, strong) UIColor *bevelColor;
@property (nonatomic, assign) BOOL sunken;
@end

@implementation MBRetroBox

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = MBPanel();
        self.bevelColor = MBGreen();
        self.opaque = YES;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    CGFloat w = rect.size.width;
    CGFloat h = rect.size.height;
    UIColor *hi = self.sunken ? MBBorderDark() : [self.bevelColor colorWithAlphaComponent:0.65];
    UIColor *lo = self.sunken ? [self.bevelColor colorWithAlphaComponent:0.45] : MBBorderDark();

    CGContextSetLineWidth(ctx, 2.0);
    // Top & Left edge
    CGContextSetStrokeColorWithColor(ctx, hi.CGColor);
    CGContextMoveToPoint(ctx, 1, h - 1);
    CGContextAddLineToPoint(ctx, 1, 1);
    CGContextAddLineToPoint(ctx, w - 1, 1);
    CGContextStrokePath(ctx);

    // Bottom & Right edge
    CGContextSetStrokeColorWithColor(ctx, lo.CGColor);
    CGContextMoveToPoint(ctx, w - 1, 1);
    CGContextAddLineToPoint(ctx, w - 1, h - 1);
    CGContextAddLineToPoint(ctx, 1, h - 1);
    CGContextStrokePath(ctx);
}

@end

// Chunky 90s beveled button
@interface MBRetroButton : UIButton
@property (nonatomic, strong) UIColor *retroTint;
@property (nonatomic, assign) BOOL activeStyle;
@end

@implementation MBRetroButton

- (instancetype)initWithTitle:(NSString *)title {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _retroTint = MBGreen();
        self.backgroundColor = MBPanelHi();
        self.layer.borderWidth = 1.5;
        self.layer.borderColor = [MBGreen() colorWithAlphaComponent:0.75].CGColor;
        self.layer.cornerRadius = 2.0;
        [self setTitle:title forState:UIControlStateNormal];
        [self setTitleColor:MBMintText() forState:UIControlStateNormal];
        self.titleLabel.font = MBMono(11.5);
        self.titleLabel.adjustsFontSizeToFitWidth = YES;
        self.titleLabel.minimumScaleFactor = 0.72;
        self.contentEdgeInsets = UIEdgeInsetsMake(4, 8, 4, 8);
    }
    return self;
}

- (void)setActiveStyle:(BOOL)activeStyle {
    _activeStyle = activeStyle;
    if (activeStyle) {
        self.backgroundColor = self.retroTint;
        [self setTitleColor:MBBgDark() forState:UIControlStateNormal];
        self.layer.borderColor = MBMintText().CGColor;
    } else {
        self.backgroundColor = MBPanelHi();
        [self setTitleColor:MBMintText() forState:UIControlStateNormal];
        self.layer.borderColor = [self.retroTint colorWithAlphaComponent:0.65].CGColor;
    }
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.72 : 1.0;
}

@end

// Subtle zero-CPU tiled CRT scanlines overlay
@interface MBScanlineOverlay : UIView
@end

@implementation MBScanlineOverlay
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.opaque = NO;
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(2, 4), NO, 1.0);
        [[UIColor clearColor] setFill];
        UIRectFill(CGRectMake(0, 0, 2, 4));
        [[UIColor colorWithRed:0.0 green:0.0 blue:0.0 alpha:0.13] setFill];
        UIRectFill(CGRectMake(0, 0, 2, 1));
        UIImage *tile = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        self.backgroundColor = tile ? [UIColor colorWithPatternImage:tile] : [UIColor clearColor];
    }
    return self;
}
@end

#pragma mark - App Detail Modal ("меню с картинкой приложения и кнопка скачать")

@interface MintBoxDetailController : UIViewController
@property (nonatomic, strong) MintBoxEntry *entry;
@property (nonatomic, copy) void (^onInstallFinished)(void);
@end

@implementation MintBoxDetailController {
    UIScrollView *_scroll;
    UIImageView *_bannerView;
    UIImageView *_iconView;
    UILabel *_titleLabel;
    UILabel *_devLabel;
    UILabel *_metaLabel;
    UILabel *_portBanner;
    UILabel *_appSyncNotice;
    UILabel *_descLabel;
    MBRetroBox *_progressBox;
    UILabel *_asciiProgressLabel;
    UILabel *_terminalLabel;
    MBRetroButton *_actionButton;
    MBRetroButton *_shareButton;
    MintBoxInstaller *_installer;
    NSString *_lastSavedPath;
    BOOL _installed;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = MBBgDark();
    _installer = [[MintBoxInstaller alloc] init];
    _installed = [MintBoxCatalog isAppInstalledWithBundleId:self.entry.bundleId];

    // Top 90s Win95-style window title bar
    UIView *titleBar = [[UIView alloc] initWithFrame:CGRectZero];
    titleBar.tag = 100;
    titleBar.backgroundColor = MBPanelHi();
    titleBar.layer.borderWidth = 1.5;
    titleBar.layer.borderColor = [MBGreen() colorWithAlphaComponent:0.7].CGColor;
    [self.view addSubview:titleBar];

    UILabel *barTitle = [[UILabel alloc] initWithFrame:CGRectZero];
    barTitle.tag = 101;
    barTitle.font = MBMono(12.0);
    barTitle.textColor = MBGreen();
    barTitle.text = [NSString stringWithFormat:@"■ %@.IPA", [self.entry.name uppercaseString]];
    barTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    [titleBar addSubview:barTitle];

    MBRetroButton *closeBtn = [[MBRetroButton alloc] initWithTitle:@"X"];
    closeBtn.tag = 102;
    closeBtn.retroTint = MBGreen();
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [titleBar addSubview:closeBtn];

    _scroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _scroll.alwaysBounceVertical = YES;
    _scroll.showsVerticalScrollIndicator = YES;
    [self.view addSubview:_scroll];

    // Hero Banner with App Artwork Picture
    _bannerView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _bannerView.contentMode = UIViewContentModeScaleAspectFill;
    _bannerView.clipsToBounds = YES;
    _bannerView.layer.borderWidth = 1.5;
    _bannerView.layer.borderColor = [MBGreen() colorWithAlphaComponent:0.65].CGColor;
    [_scroll addSubview:_bannerView];

    _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _iconView.contentMode = UIViewContentModeScaleAspectFill;
    _iconView.clipsToBounds = YES;
    _iconView.layer.cornerRadius = 14.0;
    _iconView.layer.borderWidth = 2.0;
    _iconView.layer.borderColor = MBGreen().CGColor;
    _iconView.backgroundColor = MBBgDark();
    [_bannerView addSubview:_iconView];

    __weak typeof(self) weakSelf = self;
    UIImage *icon = [MintBoxArt iconForEntry:self.entry completion:^(UIImage *loaded) {
        MintBoxDetailController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf->_iconView.image = loaded;
        strongSelf->_bannerView.image = [MintBoxArt bannerForEntry:strongSelf.entry icon:loaded size:strongSelf->_bannerView.bounds.size];
    }];
    _iconView.image = icon;

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.font = MBMono(18.0);
    _titleLabel.textColor = MBMintText();
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    _titleLabel.numberOfLines = 2;
    _titleLabel.text = self.entry.name;
    [_scroll addSubview:_titleLabel];

    _devLabel = [[UILabel alloc] init];
    _devLabel.font = MBMonoReg(11.0);
    _devLabel.textColor = MBMutedText();
    _devLabel.textAlignment = NSTextAlignmentCenter;
    _devLabel.text = [NSString stringWithFormat:@"%@  ·  v%@", self.entry.developer, self.entry.version];
    [_scroll addSubview:_devLabel];

    _metaLabel = [[UILabel alloc] init];
    _metaLabel.font = MBMono(10.5);
    _metaLabel.textColor = MBGreen();
    _metaLabel.textAlignment = NSTextAlignmentCenter;
    _metaLabel.text = [NSString stringWithFormat:@"[%@]  [iOS %@+]  [%@]  [%@]",
                       self.entry.categoryBadge, self.entry.minIOS, self.entry.arch, self.entry.sizeText];
    [_scroll addSubview:_metaLabel];

    _portBanner = [[UILabel alloc] init];
    _portBanner.font = MBMono(10.5);
    _portBanner.textColor = MBBgDark();
    _portBanner.backgroundColor = MBGreen();
    _portBanner.textAlignment = NSTextAlignmentCenter;
    _portBanner.numberOfLines = 0;
    _portBanner.layer.cornerRadius = 2.0;
    _portBanner.clipsToBounds = YES;
    if (self.entry.isModernPort) {
        _portBanner.text = self.entry.portNote.length
            ? [NSString stringWithFormat:@" ★ ПОРТ ДЛЯ СТАРЫХ iPHONE: %@ ", self.entry.portNote]
            : @" ★ ПОРТ СОВРЕМЕННОГО ПРИЛОЖЕНИЯ НА СТАРЫЙ iPHONE ";
    }
    _portBanner.hidden = !self.entry.isModernPort;
    [_scroll addSubview:_portBanner];

    BOOL hasAppSync = [MintBoxCatalog isAppSyncUnifiedInstalled];
    _appSyncNotice = [[UILabel alloc] init];
    _appSyncNotice.font = MBMono(10.5);
    _appSyncNotice.textColor = hasAppSync ? MBGreen() : MBAmber();
    _appSyncNotice.backgroundColor = MBPanel();
    _appSyncNotice.layer.borderWidth = 1.0;
    _appSyncNotice.layer.borderColor = (hasAppSync ? MBGreen() : MBAmber()).CGColor;
    _appSyncNotice.textAlignment = NSTextAlignmentCenter;
    _appSyncNotice.numberOfLines = 0;
    _appSyncNotice.text = hasAppSync
        ? @" ● AppSync Unified найден — 1-клик установка активна "
        : @" ▲ ТОЛЬКО ДЛЯ APPSYNC UNIFIED!\nУстановите твик AppSync Unified в Cydia/Sileo для установки .ipa ";
    [_scroll addSubview:_appSyncNotice];

    _descLabel = [[UILabel alloc] init];
    _descLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
    _descLabel.textColor = MBMintText();
    _descLabel.numberOfLines = 0;
    _descLabel.text = self.entry.summary;
    [_scroll addSubview:_descLabel];

    // Terminal progress box
    _progressBox = [[MBRetroBox alloc] initWithFrame:CGRectZero];
    _progressBox.sunken = YES;
    _progressBox.backgroundColor = [UIColor colorWithRed:0.015 green:0.045 blue:0.025 alpha:1.0];
    [_scroll addSubview:_progressBox];

    _asciiProgressLabel = [[UILabel alloc] init];
    _asciiProgressLabel.font = MBMono(11.0);
    _asciiProgressLabel.textColor = MBGreen();
    _asciiProgressLabel.textAlignment = NSTextAlignmentCenter;
    _asciiProgressLabel.text = @"[░░░░░░░░░░░░░░░░] 0%";
    [_progressBox addSubview:_asciiProgressLabel];

    _terminalLabel = [[UILabel alloc] init];
    _terminalLabel.font = MBMonoReg(10.5);
    _terminalLabel.textColor = MBMutedText();
    _terminalLabel.numberOfLines = 0;
    _terminalLabel.text = _installed
        ? @"> ПРИЛОЖЕНИЕ УЖЕ УСТАНОВЛЕНО. НАЖМИТЕ ОТКРЫТЬ ИЛИ ПЕРЕУСТАНОВИТЬ."
        : @"> ГОТОВ К ЗАГРУЗКЕ В 1 КЛИК (ТРЕБУЕТСЯ APPSYNC UNIFIED).";
    [_progressBox addSubview:_terminalLabel];

    // Primary Download & Install button
    _actionButton = [[MBRetroButton alloc] initWithTitle:@"▼ СКАЧАТЬ И УСТАНОВИТЬ"];
    _actionButton.titleLabel.font = MBMono(13.0);
    _actionButton.activeStyle = YES;
    [_actionButton addTarget:self action:@selector(actionTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_actionButton];

    // Secondary Share / Filza / Reinstall button
    _shareButton = [[MBRetroButton alloc] initWithTitle:@"▶ ОТКРЫТЬ ПРИЛОЖЕНИЕ"];
    _shareButton.titleLabel.font = MBMono(11.5);
    _shareButton.activeStyle = NO;
    [_shareButton addTarget:self action:@selector(secondaryTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_shareButton];

    [self refreshButtons];

    if (MBScanlinesEnabled()) {
        MBScanlineOverlay *scan = [[MBScanlineOverlay alloc] initWithFrame:self.view.bounds];
        scan.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.view addSubview:scan];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    CGFloat top = 20.0;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wpartial-availability"
    if ([self.view respondsToSelector:NSSelectorFromString(@"safeAreaInsets")]) {
        top = MAX(20.0, self.view.safeAreaInsets.top);
    }
#pragma clang diagnostic pop

    UIView *titleBar = [self.view viewWithTag:100];
    UILabel *barTitle = (UILabel *)[titleBar viewWithTag:101];
    UIButton *closeBtn = (UIButton *)[titleBar viewWithTag:102];
    titleBar.frame = CGRectMake(8, top + 4, W - 16, 36);
    barTitle.frame = CGRectMake(10, 0, titleBar.bounds.size.width - 52, 36);
    closeBtn.frame = CGRectMake(titleBar.bounds.size.width - 36, 4, 30, 28);

    CGFloat scrollY = CGRectGetMaxY(titleBar.frame) + 8;
    _scroll.frame = CGRectMake(0, scrollY, W, H - scrollY);

    CGFloat pad = 12.0;
    CGFloat cw = W - pad * 2.0;
    CGFloat y = 4.0;

    _bannerView.frame = CGRectMake(pad, y, cw, 130.0);
    _iconView.frame = CGRectMake((cw - 84.0) / 2.0, 23.0, 84.0, 84.0);
    _bannerView.image = [MintBoxArt bannerForEntry:self.entry icon:_iconView.image size:_bannerView.bounds.size];
    y = CGRectGetMaxY(_bannerView.frame) + 12.0;

    CGSize tSz = [_titleLabel sizeThatFits:CGSizeMake(cw, 80)];
    _titleLabel.frame = CGRectMake(pad, y, cw, MAX(24, tSz.height));
    y = CGRectGetMaxY(_titleLabel.frame) + 3.0;

    _devLabel.frame = CGRectMake(pad, y, cw, 18.0);
    y = CGRectGetMaxY(_devLabel.frame) + 6.0;

    _metaLabel.frame = CGRectMake(pad, y, cw, 18.0);
    y = CGRectGetMaxY(_metaLabel.frame) + 10.0;

    if (!_portBanner.hidden) {
        CGSize pSz = [_portBanner sizeThatFits:CGSizeMake(cw - 12, 80)];
        _portBanner.frame = CGRectMake(pad, y, cw, MAX(26.0, pSz.height + 10.0));
        y = CGRectGetMaxY(_portBanner.frame) + 8.0;
    }

    CGSize aSz = [_appSyncNotice sizeThatFits:CGSizeMake(cw - 14, 90)];
    _appSyncNotice.frame = CGRectMake(pad, y, cw, MAX(34.0, aSz.height + 12.0));
    y = CGRectGetMaxY(_appSyncNotice.frame) + 12.0;

    CGSize dSz = [_descLabel sizeThatFits:CGSizeMake(cw, 400)];
    _descLabel.frame = CGRectMake(pad, y, cw, MAX(36.0, dSz.height + 4.0));
    y = CGRectGetMaxY(_descLabel.frame) + 14.0;

    CGSize logSz = [_terminalLabel sizeThatFits:CGSizeMake(cw - 20, 120)];
    CGFloat boxH = 34.0 + MAX(28.0, logSz.height + 8.0);
    _progressBox.frame = CGRectMake(pad, y, cw, boxH);
    _asciiProgressLabel.frame = CGRectMake(10, 8, cw - 20, 18);
    _terminalLabel.frame = CGRectMake(10, 28, cw - 20, MAX(24.0, logSz.height + 4.0));
    [_progressBox setNeedsDisplay];
    y = CGRectGetMaxY(_progressBox.frame) + 12.0;

    _actionButton.frame = CGRectMake(pad, y, cw, 46.0);
    y = CGRectGetMaxY(_actionButton.frame) + 10.0;

    if (!_shareButton.hidden) {
        _shareButton.frame = CGRectMake(pad, y, cw, 38.0);
        y = CGRectGetMaxY(_shareButton.frame) + 16.0;
    } else {
        y += 12.0;
    }

    _scroll.contentSize = CGSizeMake(W, y);
}

- (void)refreshButtons {
    if (_installer.isBusy) {
        _actionButton.retroTint = MBDanger();
        _actionButton.activeStyle = YES;
        [_actionButton setTitle:@"✕ ОТМЕНИТЬ ЗАГРУЗКУ" forState:UIControlStateNormal];
        _shareButton.hidden = YES;
    } else if (_installed && self.entry.bundleId.length) {
        _actionButton.retroTint = MBGreen();
        _actionButton.activeStyle = YES;
        [_actionButton setTitle:@"▶ ОТКРЫТЬ ПРИЛОЖЕНИЕ" forState:UIControlStateNormal];
        _shareButton.hidden = NO;
        [_shareButton setTitle:@"▼ ПЕРЕУСТАНОВИТЬ .IPA" forState:UIControlStateNormal];
    } else {
        _actionButton.retroTint = MBGreen();
        _actionButton.activeStyle = YES;
        [_actionButton setTitle:@"▼ СКАЧАТЬ И УСТАНОВИТЬ (1 КЛИК)" forState:UIControlStateNormal];
        _shareButton.hidden = (_lastSavedPath.length == 0);
        if (!_shareButton.hidden) {
            [_shareButton setTitle:@"💾 ПОДЕЛИТЬСЯ / ОТКРЫТЬ .IPA В FILZA" forState:UIControlStateNormal];
        }
    }
    [self.view setNeedsLayout];
}

- (NSString *)asciiBarForProgress:(float)p {
    int total = 16;
    int filled = (int)lroundf(p * (float)total);
    if (filled < 0) filled = 0;
    if (filled > total) filled = total;
    NSMutableString *s = [NSMutableString stringWithString:@"["];
    for (int i = 0; i < total; i++) {
        [s appendString:(i < filled) ? @"█" : @"░"];
    }
    [s appendFormat:@"] %d%%", (int)lroundf(p * 100.0f)];
    return s;
}

- (void)startDownloadFlow {
    _lastSavedPath = nil;
    _asciiProgressLabel.text = [self asciiBarForProgress:0.0f];
    _terminalLabel.textColor = MBGreen();
    _terminalLabel.text = @"> ЗАПУСК ЗАГРУЗКИ...";

    __weak typeof(self) weakSelf = self;
    [_installer downloadAndInstallURL:self.entry.ipaURL
                              entryId:self.entry.entryId
                             bundleId:self.entry.bundleId
                             progress:^(float progress, int64_t written, int64_t total, NSString *statusLine) {
        MintBoxDetailController *s = weakSelf;
        if (!s) return;
        s->_asciiProgressLabel.text = [s asciiBarForProgress:progress];
        s->_terminalLabel.text = statusLine;
        [s.view setNeedsLayout];
    } completion:^(BOOL success, NSString *savedPath, NSString *message) {
        MintBoxDetailController *s = weakSelf;
        if (!s) return;
        s->_lastSavedPath = savedPath;
        if (success) {
            s->_installed = YES;
            s->_asciiProgressLabel.text = [s asciiBarForProgress:1.0f];
            s->_terminalLabel.textColor = MBGreen();
            s->_terminalLabel.text = [NSString stringWithFormat:@"> %@", message];
            if (s.onInstallFinished) s.onInstallFinished();
        } else {
            s->_terminalLabel.textColor = MBAmber();
            s->_terminalLabel.text = [NSString stringWithFormat:@"> %@", message];
        }
        [s refreshButtons];
    }];
    [self refreshButtons];
}

- (void)actionTapped {
    if (_installer.isBusy) {
        [_installer cancelCurrentTask];
        _terminalLabel.textColor = MBAmber();
        _terminalLabel.text = @"> ЗАГРУЗКА ОСТАНОВЛЕНА ПОЛЬЗОВАТЕЛЕМ.";
        [self refreshButtons];
        return;
    }
    if (_installed && self.entry.bundleId.length) {
        if (![MintBoxInstaller launchBundleId:self.entry.bundleId]) {
            _terminalLabel.textColor = MBAmber();
            _terminalLabel.text = @"> ОТКРОЙТЕ ПРИЛОЖЕНИЕ С РАБОЧЕГО СТОЛА.";
        }
        return;
    }
    [self startDownloadFlow];
}

- (void)secondaryTapped {
    if (_installed) {
        [self startDownloadFlow];
        return;
    }
    if (_lastSavedPath.length && [[NSFileManager defaultManager] fileExistsAtPath:_lastSavedPath]) {
        NSURL *u = [NSURL fileURLWithPath:_lastSavedPath];
        UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:@[u] applicationActivities:nil];
        [self presentViewController:av animated:YES completion:nil];
    }
}

- (void)closeTapped {
    if (_installer.isBusy) {
        [_installer cancelCurrentTask];
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - App Catalog Cell

@interface MintBoxAppCell : UITableViewCell
@property (nonatomic, strong) MBRetroBox *card;
@property (nonatomic, strong) UIImageView *artView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) UILabel *arrowLabel;
@property (nonatomic, copy) NSString *boundEntryId;
@end

@implementation MintBoxAppCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = MBBgDark();
        self.contentView.backgroundColor = MBBgDark();
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = [[MBRetroBox alloc] initWithFrame:CGRectZero];
        [self.contentView addSubview:_card];

        _artView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _artView.contentMode = UIViewContentModeScaleAspectFill;
        _artView.clipsToBounds = YES;
        _artView.layer.cornerRadius = 8.0;
        _artView.layer.borderWidth = 1.5;
        _artView.layer.borderColor = [MBGreen() colorWithAlphaComponent:0.85].CGColor;
        _artView.backgroundColor = MBBgDark();
        [_card addSubview:_artView];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.font = MBMono(13.5);
        _nameLabel.textColor = MBMintText();
        [_card addSubview:_nameLabel];

        _badgeLabel = [[UILabel alloc] init];
        _badgeLabel.font = MBMono(9.0);
        _badgeLabel.textColor = MBBgDark();
        _badgeLabel.backgroundColor = MBGreen();
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.layer.cornerRadius = 2.0;
        _badgeLabel.clipsToBounds = YES;
        [_card addSubview:_badgeLabel];

        _subLabel = [[UILabel alloc] init];
        _subLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
        _subLabel.textColor = MBMutedText();
        _subLabel.numberOfLines = 2;
        [_card addSubview:_subLabel];

        _metaLabel = [[UILabel alloc] init];
        _metaLabel.font = MBMonoReg(9.5);
        _metaLabel.textColor = [MBGreen() colorWithAlphaComponent:0.85];
        [_card addSubview:_metaLabel];

        _arrowLabel = [[UILabel alloc] init];
        _arrowLabel.font = MBMono(14.0);
        _arrowLabel.textColor = MBGreen();
        _arrowLabel.textAlignment = NSTextAlignmentCenter;
        _arrowLabel.text = @"▶";
        [_card addSubview:_arrowLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.contentView.bounds.size.width;
    CGFloat H = self.contentView.bounds.size.height;
    _card.frame = CGRectMake(8, 4, W - 16, H - 8);
    [_card setNeedsDisplay];

    CGFloat cw = _card.bounds.size.width;
    CGFloat ch = _card.bounds.size.height;
    _artView.frame = CGRectMake(10, (ch - 58.0) / 2.0, 58.0, 58.0);

    CGFloat tx = 78.0;
    CGFloat arrowW = 24.0;
    CGFloat rightEdge = cw - arrowW - 8.0;

    CGFloat badgeW = 60.0;
    _badgeLabel.frame = CGRectMake(rightEdge - badgeW, 10, badgeW, 16);
    _nameLabel.frame = CGRectMake(tx, 8, MAX(60.0, rightEdge - badgeW - tx - 6.0), 18);
    _subLabel.frame = CGRectMake(tx, 28, MAX(80.0, rightEdge - tx), 30);
    _metaLabel.frame = CGRectMake(tx, 60, MAX(80.0, rightEdge - tx), 14);
    _arrowLabel.frame = CGRectMake(cw - arrowW - 4, 0, arrowW, ch);
}

@end

#pragma mark - Main Store View Controller

@interface MintBoxStoreViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@end

@implementation MintBoxStoreViewController {
    UIView *_headerView;
    UILabel *_logoLabel;
    UILabel *_subHeaderLabel;
    MBRetroButton *_addURLBtn;
    MBRetroButton *_refreshBtn;

    UIButton *_appSyncBanner;
    UITextField *_searchField;
    NSArray<MBRetroButton *> *_tabButtons;
    NSArray<NSString *> *_tabKeys;
    NSInteger _selectedTab;

    UITableView *_tableView;
    UILabel *_footerStatusLabel;

    NSArray<MintBoxEntry *> *_allEntries;
    NSArray<MintBoxEntry *> *_filteredEntries;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = MBBgDark();

    _tabKeys = @[ @"all", @"ports", @"games", @"tools" ];
    _selectedTab = 0;

    [self buildUI];
    _allEntries = [MintBoxCatalog loadLocalCatalog];
    [self applyFilter];
    [self refreshAppSyncBanner];
    [self syncRemoteCatalogSilent:YES];

    CocxaceLog(@"MintBox", @"info", @"app_open", @"MintBox 95 opened (localApps=%lu appSync=%d)",
               (unsigned long)_allEntries.count, (int)[MintBoxCatalog isAppSyncUnifiedInstalled]);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshAppSyncBanner];
    [_tableView reloadData];
}

- (void)buildUI {
    _headerView = [[UIView alloc] init];
    _headerView.backgroundColor = MBPanelHi();
    _headerView.layer.borderWidth = 1.5;
    _headerView.layer.borderColor = [MBGreen() colorWithAlphaComponent:0.75].CGColor;
    [self.view addSubview:_headerView];

    _logoLabel = [[UILabel alloc] init];
    _logoLabel.font = MBMono(15.5);
    _logoLabel.textColor = MBGreen();
    _logoLabel.text = @"[ MINTBOX '95 ]";
    [_headerView addSubview:_logoLabel];

    _subHeaderLabel = [[UILabel alloc] init];
    _subHeaderLabel.font = MBMonoReg(9.0);
    _subHeaderLabel.textColor = MBMutedText();
    _subHeaderLabel.text = @"LEGACY iOS IPA ARCHIVE · 1-CLICK";
    [_headerView addSubview:_subHeaderLabel];

    _addURLBtn = [[MBRetroButton alloc] initWithTitle:@"+IPA"];
    _addURLBtn.titleLabel.font = MBMono(10.5);
    [_addURLBtn addTarget:self action:@selector(openCustomURLPrompt) forControlEvents:UIControlEventTouchUpInside];
    [_headerView addSubview:_addURLBtn];

    _refreshBtn = [[MBRetroButton alloc] initWithTitle:@"↻"];
    _refreshBtn.titleLabel.font = MBMono(14.0);
    [_refreshBtn addTarget:self action:@selector(refreshTapped) forControlEvents:UIControlEventTouchUpInside];
    [_headerView addSubview:_refreshBtn];

    // AppSync Unified mandatory notice banner
    _appSyncBanner = [UIButton buttonWithType:UIButtonTypeCustom];
    _appSyncBanner.backgroundColor = MBPanel();
    _appSyncBanner.layer.borderWidth = 1.0;
    _appSyncBanner.titleLabel.font = MBMono(10.0);
    _appSyncBanner.titleLabel.numberOfLines = 2;
    _appSyncBanner.titleLabel.textAlignment = NSTextAlignmentCenter;
    _appSyncBanner.contentEdgeInsets = UIEdgeInsetsMake(4, 8, 4, 8);
    [_appSyncBanner addTarget:self action:@selector(showAppSyncInfo) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_appSyncBanner];

    // Retro terminal search field
    _searchField = [[UITextField alloc] init];
    _searchField.backgroundColor = [UIColor colorWithRed:0.015 green:0.045 blue:0.025 alpha:1.0];
    _searchField.layer.borderWidth = 1.0;
    _searchField.layer.borderColor = [MBGreen() colorWithAlphaComponent:0.45].CGColor;
    _searchField.font = MBMonoReg(12.0);
    _searchField.textColor = MBMintText();
    _searchField.tintColor = MBGreen();
    _searchField.returnKeyType = UIReturnKeySearch;
    _searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    _searchField.delegate = self;
    _searchField.attributedPlaceholder = [[NSAttributedString alloc]
        initWithString:@" > ПОИСК ИГР, ПРИЛОЖЕНИЙ И ПОРТОВ..."
            attributes:@{ NSForegroundColorAttributeName : MBMutedText() }];
    UIView *leftPad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 28)];
    _searchField.leftView = leftPad;
    _searchField.leftViewMode = UITextFieldViewModeAlways;
    [_searchField addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged];
    [self.view addSubview:_searchField];

    // Category tabs
    NSArray<NSString *> *titles = @[ @"ВСЕ", @"ПОРТЫ", @"ИГРЫ", @"УТИЛИТЫ" ];
    NSMutableArray<MBRetroButton *> *tabs = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles.count; i++) {
        MBRetroButton *b = [[MBRetroButton alloc] initWithTitle:titles[i]];
        b.tag = (NSInteger)i;
        b.titleLabel.font = MBMono(10.5);
        b.activeStyle = (i == 0);
        [b addTarget:self action:@selector(tabTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:b];
        [tabs addObject:b];
    }
    _tabButtons = [tabs copy];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.backgroundColor = MBBgDark();
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 86.0;
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:_tableView];

    _footerStatusLabel = [[UILabel alloc] init];
    _footerStatusLabel.backgroundColor = MBPanel();
    _footerStatusLabel.font = MBMonoReg(9.5);
    _footerStatusLabel.textColor = MBMutedText();
    _footerStatusLabel.textAlignment = NSTextAlignmentCenter;
    _footerStatusLabel.layer.borderWidth = 1.0;
    _footerStatusLabel.layer.borderColor = [MBGreen() colorWithAlphaComponent:0.35].CGColor;
    [self.view addSubview:_footerStatusLabel];

    if (MBScanlinesEnabled()) {
        MBScanlineOverlay *scan = [[MBScanlineOverlay alloc] initWithFrame:self.view.bounds];
        scan.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.view addSubview:scan];
    }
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

    _headerView.frame = CGRectMake(8, top + 4, W - 16, 46);
    CGFloat hw = _headerView.bounds.size.width;
    _refreshBtn.frame = CGRectMake(hw - 36, 7, 30, 32);
    _addURLBtn.frame = CGRectMake(hw - 88, 7, 48, 32);
    _logoLabel.frame = CGRectMake(10, 5, hw - 102, 20);
    _subHeaderLabel.frame = CGRectMake(10, 26, hw - 102, 14);

    CGFloat y = CGRectGetMaxY(_headerView.frame) + 6;
    _appSyncBanner.frame = CGRectMake(8, y, W - 16, 34);

    y = CGRectGetMaxY(_appSyncBanner.frame) + 6;
    _searchField.frame = CGRectMake(8, y, W - 16, 30);

    y = CGRectGetMaxY(_searchField.frame) + 6;
    CGFloat gap = 4.0;
    CGFloat tabW = floor((W - 16.0 - gap * (_tabButtons.count - 1)) / (CGFloat)_tabButtons.count);
    for (NSUInteger i = 0; i < _tabButtons.count; i++) {
        _tabButtons[i].frame = CGRectMake(8 + i * (tabW + gap), y, tabW, 28);
    }

    y += 34.0;
    CGFloat footerH = 22.0;
    _footerStatusLabel.frame = CGRectMake(0, H - bot - footerH, W, footerH);
    _tableView.frame = CGRectMake(0, y, W, H - bot - footerH - y);
}

- (void)refreshAppSyncBanner {
    BOOL ok = [MintBoxCatalog isAppSyncUnifiedInstalled];
    if (ok) {
        [_appSyncBanner setTitle:@"● APPSYNC UNIFIED: УСТАНОВЛЕН (1-КЛИК ГОТОВ) [?]" forState:UIControlStateNormal];
        [_appSyncBanner setTitleColor:MBGreen() forState:UIControlStateNormal];
        _appSyncBanner.layer.borderColor = [MBGreen() colorWithAlphaComponent:0.75].CGColor;
    } else {
        [_appSyncBanner setTitle:@"▲ ТОЛЬКО ДЛЯ APPSYNC UNIFIED — НАЖМИ ДЛЯ НАСТРОЙКИ" forState:UIControlStateNormal];
        [_appSyncBanner setTitleColor:MBAmber() forState:UIControlStateNormal];
        _appSyncBanner.layer.borderColor = [MBAmber() colorWithAlphaComponent:0.85].CGColor;
    }
}

- (void)showAppSyncInfo {
    BOOL ok = [MintBoxCatalog isAppSyncUnifiedInstalled];
    NSString *msg = ok
        ? @"Твик AppSync Unified обнаружен на устройстве!\n\nВы можете скачивать и устанавливать любые .ipa (игры, утилиты и порты новых приложений для старых iPhone) в 1 клик."
        : @"MintBox '95 работает ТОЛЬКО на устройствах с твиком AppSync Unified!\n\nБез AppSync Unified система iOS запретит установку неподписанных и старых .ipa файлов.\n\nКак установить:\n1. Откройте Cydia / Sileo / Zebra\n2. Добавьте репо Karen: https://cydia.akemi.ai/\n3. Установите «AppSync Unified» и сделайте Respring.";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"AppSync Unified"
                                                              message:msg
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Скопировать cydia.akemi.ai" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [UIPasteboard generalPasteboard].string = @"https://cydia.akemi.ai/";
        _footerStatusLabel.text = @"СКОПИРОВАНО: https://cydia.akemi.ai/";
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)applyFilter {
    NSString *cat = _tabKeys[(NSUInteger)_selectedTab];
    NSString *q = [[_searchField.text ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];

    NSMutableArray<MintBoxEntry *> *res = [NSMutableArray array];
    for (MintBoxEntry *e in _allEntries) {
        if (![cat isEqualToString:@"all"]) {
            if ([cat isEqualToString:@"ports"]) {
                if (!e.isModernPort && ![e.category isEqualToString:@"ports"]) continue;
            } else if (![e.category isEqualToString:cat]) {
                continue;
            }
        }
        if (q.length > 0) {
            NSString *hay = [[NSString stringWithFormat:@"%@ %@ %@ %@ %@", e.name, e.subtitle, e.summary, e.developer, e.categoryBadge] lowercaseString];
            if ([hay rangeOfString:q].location == NSNotFound) continue;
        }
        [res addObject:e];
    }
    _filteredEntries = [res copy];
    [_tableView reloadData];
    _footerStatusLabel.text = [NSString stringWithFormat:@"ПОКАЗАНО: %lu ИЗ %lu  ·  APPSYNC UNIFIED  ·  iOS %@",
                               (unsigned long)_filteredEntries.count,
                               (unsigned long)_allEntries.count,
                               [[UIDevice currentDevice] systemVersion]];
}

- (void)tabTapped:(MBRetroButton *)sender {
    _selectedTab = sender.tag;
    for (MBRetroButton *b in _tabButtons) {
        b.activeStyle = (b.tag == _selectedTab);
    }
    [self applyFilter];
}

- (void)searchChanged {
    [self applyFilter];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

- (void)refreshTapped {
    [self syncRemoteCatalogSilent:NO];
}

- (void)syncRemoteCatalogSilent:(BOOL)silent {
    if (!silent) _footerStatusLabel.text = @"ОБНОВЛЕНИЕ КАТАЛОГА С СЕРВЕРА...";
    __weak typeof(self) weakSelf = self;
    [MintBoxCatalog fetchRemoteCatalogWithCompletion:^(NSArray<MintBoxEntry *> *entries, NSString *errorMsg) {
        MintBoxStoreViewController *s = weakSelf;
        if (!s) return;
        if (entries.count > 0) {
            s->_allEntries = entries;
            [s applyFilter];
            if (!silent) s->_footerStatusLabel.text = [NSString stringWithFormat:@"КАТАЛОГ ОБНОВЛЁН: %lu ПРИЛОЖЕНИЙ", (unsigned long)entries.count];
        } else if (!silent) {
            s->_footerStatusLabel.text = [NSString stringWithFormat:@"ОФЛАЙН РЕЖИМ (%@)", errorMsg ?: @"нет сети"];
        }
    }];
}

- (void)openCustomURLPrompt {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"+ Установить свой .IPA"
                                                              message:@"Вставьте прямую ссылку на .ipa (любой порт, игру или приложение). Требуется AppSync Unified."
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"https://example.com/App.ipa";
        tf.keyboardType = UIKeyboardTypeURL;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Название (необязательно)";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Открыть" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *url = [ac.textFields[0].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *title = [ac.textFields[1].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!url.length) return;
        if (!title.length) title = [[url lastPathComponent] stringByDeletingPathExtension] ?: @"Custom App";
        MintBoxEntry *custom = [MintBoxEntry entryFromDictionary:@{
            @"id": [NSString stringWithFormat:@"custom_%ld", (long)time(NULL)],
            @"name": title,
            @"subtitle": @"Пользовательский .ipa по прямой ссылке",
            @"summary": [NSString stringWithFormat:@"Установка пользовательского пакета .ipa по ссылке:\n%@\n\nТребуется установленный твик AppSync Unified.", url],
            @"category": @"ports",
            @"categoryBadge": @"CUSTOM",
            @"version": @"IPA",
            @"minIOS": @"10.0",
            @"arch": @"arm64/armv7",
            @"size": @"URL",
            @"developer": @"Custom Link",
            @"ipaURL": url,
            @"isModernPort": @YES,
            @"portNote": @"Прямая загрузка .ipa по вашей ссылке"
        }];
        if (custom) [self presentDetailForEntry:custom];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)presentDetailForEntry:(MintBoxEntry *)entry {
    MintBoxDetailController *detail = [[MintBoxDetailController alloc] init];
    detail.entry = entry;
    __weak typeof(self) weakSelf = self;
    detail.onInstallFinished = ^{
        MintBoxStoreViewController *s = weakSelf;
        if (s) [s->_tableView reloadData];
    };
    detail.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:detail animated:YES completion:nil];
}

#pragma mark - TableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_filteredEntries.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"MintBoxAppCell";
    MintBoxAppCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[MintBoxAppCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
    }
    MintBoxEntry *e = _filteredEntries[(NSUInteger)indexPath.row];
    cell.boundEntryId = e.entryId;
    cell.nameLabel.text = e.name;
    cell.subLabel.text = e.subtitle;

    BOOL inst = [MintBoxCatalog isAppInstalledWithBundleId:e.bundleId];
    cell.badgeLabel.text = inst ? @"УСТАН." : e.categoryBadge;
    cell.badgeLabel.backgroundColor = inst ? MBAmber() : [MintBoxArt colorFromHex:e.accentHex fallback:MBGreen()];

    cell.metaLabel.text = [NSString stringWithFormat:@"v%@ · iOS %@+ · %@%@",
                           e.version, e.minIOS, e.sizeText, e.isModernPort ? @" · ★ ПОРТ" : @""];

    __weak MintBoxAppCell *weakCell = cell;
    NSString *expectedId = e.entryId;
    cell.artView.image = [MintBoxArt iconForEntry:e completion:^(UIImage *loaded) {
        MintBoxAppCell *sc = weakCell;
        if (sc && [sc.boundEntryId isEqualToString:expectedId]) {
            sc.artView.image = loaded;
        }
    }];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [_searchField resignFirstResponder];
    MintBoxEntry *e = _filteredEntries[(NSUInteger)indexPath.row];
    [self presentDetailForEntry:e];
}

@end

#pragma mark - App Delegate & main

@interface MintBoxAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation MintBoxAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    self.window.backgroundColor = MBBgDark();
    self.window.rootViewController = [[MintBoxStoreViewController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, @"MintBoxAppDelegate");
    }
}
