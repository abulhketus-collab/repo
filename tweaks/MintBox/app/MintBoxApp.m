// MintBox '95 v1.1.0 — Soapy Dreamy White-and-Green 90s IPA Store for iOS 10.3.3 - 12.5.8
// Designed for legacy iPhones with AppSync Unified (1-click .ipa install).
// Author: @cocxace

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreFoundation/CoreFoundation.h>
#import <time.h>
#import "MintBoxCatalog.h"
#import "MintBoxInstaller.h"
#import "MintBoxArt.h"
#import "../CocxaceLog.h"

#pragma mark - Soapy White & Mint 90s Palette

static UIColor *MBMilkBg(void)      { return [UIColor colorWithRed:0.945 green:0.988 blue:0.960 alpha:1.0]; } // #F1FCF5
static UIColor *MBCardWhite(void)   { return [UIColor colorWithRed:1.000 green:1.000 blue:1.000 alpha:0.86]; }
static UIColor *MBGreenMain(void)   { return [UIColor colorWithRed:0.125 green:0.675 blue:0.380 alpha:1.0]; } // #20AC61
static UIColor *MBGreenBright(void) { return [UIColor colorWithRed:0.255 green:0.820 blue:0.490 alpha:1.0]; } // #41D17D
static UIColor *MBGreenDeep(void)   { return [UIColor colorWithRed:0.067 green:0.376 blue:0.204 alpha:1.0]; } // #116034
static UIColor *MBTextDark(void)    { return [UIColor colorWithRed:0.063 green:0.259 blue:0.145 alpha:1.0]; } // #104225
static UIColor *MBTextSoft(void)    { return [UIColor colorWithRed:0.275 green:0.510 blue:0.373 alpha:1.0]; } // #46825F
static UIColor *MBMintBorder(void)  { return [UIColor colorWithRed:0.600 green:0.875 blue:0.706 alpha:0.95]; } // #99DFB4
static UIColor *MBMintSoftBg(void)  { return [UIColor colorWithRed:0.855 green:0.965 blue:0.895 alpha:1.0]; } // #DAF6E4
static UIColor *MBAmberText(void)   { return [UIColor colorWithRed:0.720 green:0.440 blue:0.040 alpha:1.0]; }
static UIColor *MBAmberBg(void)     { return [UIColor colorWithRed:1.000 green:0.965 blue:0.855 alpha:0.95]; }
static UIColor *MBDanger(void)      { return [UIColor colorWithRed:0.860 green:0.240 blue:0.260 alpha:1.0]; }

static UIFont *MBMono(CGFloat size) {
    return [UIFont fontWithName:@"Menlo-Bold" size:size]
        ?: [UIFont boldSystemFontOfSize:size];
}

// Dreamy soapy 90s white-and-mint backdrop with soft pastel glowing bokeh clouds + light blur veil
@interface MBSoapyBackdropView : UIView
@end

@implementation MBSoapyBackdropView {
    UIImageView *_glowCanvas;
    UIVisualEffectView *_frostVeil;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        _glowCanvas = [[UIImageView alloc] initWithFrame:self.bounds];
        _glowCanvas.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _glowCanvas.contentMode = UIViewContentModeScaleToFill;
        [self addSubview:_glowCanvas];

        // Light frosted "мыльный" glass veil over the pastel mint orbs
        _frostVeil = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleExtraLight]];
        _frostVeil.frame = self.bounds;
        _frostVeil.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _frostVeil.alpha = 0.52;
        [self addSubview:_frostVeil];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (_glowCanvas.image == nil && self.bounds.size.width > 10 && self.bounds.size.height > 10) {
        CGSize sz = CGSizeMake(180, 320);
        UIGraphicsBeginImageContextWithOptions(sz, YES, 1.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();

        NSArray *bg = @[
            (__bridge id)[UIColor colorWithRed:0.985 green:1.000 blue:0.992 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithRed:0.900 green:0.978 blue:0.928 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithRed:0.815 green:0.950 blue:0.865 alpha:1.0].CGColor
        ];
        CGFloat locs[3] = {0.0, 0.55, 1.0};
        CGGradientRef g = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)bg, locs);
        CGContextDrawLinearGradient(ctx, g, CGPointZero, CGPointMake(0, sz.height), 0);
        CGGradientRelease(g);

        // Soft glowing mint orbs
        struct { CGFloat x, y, r, a; } orbs[4] = {
            { 28, 52, 105, 0.42 },
            { 160, 130, 115, 0.38 },
            { 40, 240, 120, 0.35 },
            { 148, 290, 95, 0.40 }
        };
        for (int i = 0; i < 4; i++) {
            NSArray *oc = @[
                (__bridge id)[UIColor colorWithRed:0.32 green:0.88 blue:0.55 alpha:orbs[i].a].CGColor,
                (__bridge id)[UIColor colorWithRed:0.32 green:0.88 blue:0.55 alpha:0.0].CGColor
            ];
            CGGradientRef og = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)oc, NULL);
            CGPoint pt = CGPointMake(orbs[i].x, orbs[i].y);
            CGContextDrawRadialGradient(ctx, og, pt, 4, pt, orbs[i].r, 0);
            CGGradientRelease(og);
        }
        CGColorSpaceRelease(cs);
        _glowCanvas.image = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    }
}

@end

// Milky frosted 90s glossy white-mint card with soft emerald glow shadow
@interface MBGlossCard : UIView
@end

@implementation MBGlossCard {
    CAGradientLayer *_topSheen;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = MBCardWhite();
        self.layer.cornerRadius = 14.0;
        self.layer.borderWidth = 1.25;
        self.layer.borderColor = MBMintBorder().CGColor;
        self.layer.shadowColor = MBGreenMain().CGColor;
        self.layer.shadowOpacity = 0.14f;
        self.layer.shadowRadius = 7.0f;
        self.layer.shadowOffset = CGSizeMake(0, 3);

        _topSheen = [CAGradientLayer layer];
        _topSheen.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.88].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
        ];
        _topSheen.cornerRadius = 13.0;
        [self.layer insertSublayer:_topSheen atIndex:0];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _topSheen.frame = CGRectMake(1, 1, self.bounds.size.width - 2, MIN(28.0, self.bounds.size.height * 0.42));
}

@end

// Soapy glossy 90s candy/mint button (signature white-green glossy pill look)
@interface MBGlossButton : UIButton
@property (nonatomic, assign) BOOL primaryStyle;
@property (nonatomic, strong) UIColor *customTopColor;
@property (nonatomic, strong) UIColor *customBottomColor;
@end

@implementation MBGlossButton {
    CAGradientLayer *_bgGrad;
    CAGradientLayer *_glossLayer;
}

- (instancetype)initWithTitle:(NSString *)title {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.layer.cornerRadius = 10.0;
        self.clipsToBounds = YES;
        self.layer.borderWidth = 1.2;

        _bgGrad = [CAGradientLayer layer];
        [self.layer insertSublayer:_bgGrad atIndex:0];

        _glossLayer = [CAGradientLayer layer];
        _glossLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.62].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.06].CGColor
        ];
        [self.layer insertSublayer:_glossLayer atIndex:1];

        [self setTitle:title forState:UIControlStateNormal];
        self.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
        self.titleLabel.adjustsFontSizeToFitWidth = YES;
        self.titleLabel.minimumScaleFactor = 0.72;
        self.contentEdgeInsets = UIEdgeInsetsMake(4, 8, 4, 8);
        self.primaryStyle = NO;
    }
    return self;
}

- (void)setPrimaryStyle:(BOOL)primaryStyle {
    _primaryStyle = primaryStyle;
    [self updateColors];
}

- (void)updateColors {
    if (self.customTopColor && self.customBottomColor) {
        _bgGrad.colors = @[ (__bridge id)self.customTopColor.CGColor, (__bridge id)self.customBottomColor.CGColor ];
        self.layer.borderColor = self.customBottomColor.CGColor;
        [self setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    } else if (self.primaryStyle) {
        _bgGrad.colors = @[ (__bridge id)MBGreenBright().CGColor, (__bridge id)MBGreenMain().CGColor ];
        self.layer.borderColor = MBGreenDeep().CGColor;
        [self setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    } else {
        _bgGrad.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.95].CGColor,
            (__bridge id)[UIColor colorWithRed:0.87 green:0.97 blue:0.91 alpha:0.95].CGColor
        ];
        self.layer.borderColor = MBMintBorder().CGColor;
        [self setTitleColor:MBGreenDeep() forState:UIControlStateNormal];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _bgGrad.frame = self.bounds;
    _glossLayer.frame = CGRectMake(2, 1, MAX(0, self.bounds.size.width - 4), self.bounds.size.height * 0.48);
    _glossLayer.cornerRadius = MAX(2, self.layer.cornerRadius - 2);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.74 : 1.0;
}

@end

#pragma mark - Fullscreen Screenshot Lightbox

@interface MBScreenshotViewerController : UIViewController <UIScrollViewDelegate>
@property (nonatomic, copy) NSArray<UIImage *> *images;
@property (nonatomic, copy) NSString *appTitle;
@property (nonatomic, assign) NSInteger startIndex;
@end

@implementation MBScreenshotViewerController {
    UIScrollView *_pager;
    UILabel *_titleLabel;
    UIButton *_closeBtn;
    NSArray<UIImageView *> *_zoomImageViews;
    BOOL _didInitialScroll;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.03 green:0.08 blue:0.05 alpha:0.97];

    _pager = [[UIScrollView alloc] init];
    _pager.pagingEnabled = YES;
    _pager.showsHorizontalScrollIndicator = NO;
    _pager.delegate = self;
    [self.view addSubview:_pager];

    NSMutableArray<UIImageView *> *ivs = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.images.count; i++) {
        UIScrollView *zoomer = [[UIScrollView alloc] init];
        zoomer.tag = 500 + (NSInteger)i;
        zoomer.minimumZoomScale = 1.0;
        zoomer.maximumZoomScale = 3.0;
        zoomer.showsHorizontalScrollIndicator = NO;
        zoomer.showsVerticalScrollIndicator = NO;
        zoomer.delegate = self;
        [_pager addSubview:zoomer];

        UIImageView *iv = [[UIImageView alloc] initWithImage:self.images[i]];
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.clipsToBounds = YES;
        [zoomer addSubview:iv];
        [ivs addObject:iv];
    }
    _zoomImageViews = [ivs copy];

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    _titleLabel.textColor = [UIColor whiteColor];
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:_titleLabel];

    _closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _closeBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
    _closeBtn.layer.cornerRadius = 15.0;
    [_closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [_closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
    [_closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_closeBtn];

    [self updateCounterForIndex:self.startIndex];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    CGFloat top = 24.0;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wpartial-availability"
    if ([self.view respondsToSelector:NSSelectorFromString(@"safeAreaInsets")]) {
        top = MAX(24.0, self.view.safeAreaInsets.top + 4.0);
    }
#pragma clang diagnostic pop

    _titleLabel.frame = CGRectMake(48, top, W - 96, 30);
    _closeBtn.frame = CGRectMake(W - 42, top, 30, 30);

    CGFloat py = top + 36.0;
    CGFloat ph = H - py - 14.0;
    _pager.frame = CGRectMake(0, py, W, ph);
    _pager.contentSize = CGSizeMake(W * MAX((NSUInteger)1, self.images.count), ph);

    for (NSUInteger i = 0; i < self.images.count; i++) {
        UIScrollView *zoomer = (UIScrollView *)[_pager viewWithTag:500 + (NSInteger)i];
        zoomer.frame = CGRectMake(i * W, 0, W, ph);
        zoomer.contentSize = CGSizeMake(W, ph);
        _zoomImageViews[i].frame = CGRectMake(8, 8, W - 16, ph - 16);
    }

    if (!_didInitialScroll && self.startIndex > 0 && self.startIndex < (NSInteger)self.images.count) {
        _didInitialScroll = YES;
        [_pager setContentOffset:CGPointMake(W * self.startIndex, 0) animated:NO];
    }
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    if (scrollView == _pager) return nil;
    NSInteger idx = scrollView.tag - 500;
    if (idx >= 0 && idx < (NSInteger)_zoomImageViews.count) return _zoomImageViews[(NSUInteger)idx];
    return nil;
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    if (scrollView == _pager && scrollView.bounds.size.width > 10) {
        NSInteger idx = (NSInteger)lround(scrollView.contentOffset.x / scrollView.bounds.size.width);
        [self updateCounterForIndex:idx];
    }
}

- (void)updateCounterForIndex:(NSInteger)idx {
    NSInteger total = (NSInteger)self.images.count;
    NSInteger cur = MAX(0, MIN(idx, total - 1)) + 1;
    _titleLabel.text = [NSString stringWithFormat:@"%ld / %ld  ·  %@", (long)cur, (long)total, self.appTitle ?: @"Скриншот"];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - App Detail Modal

@interface MintBoxDetailController : UIViewController
@property (nonatomic, strong) MintBoxEntry *entry;
@property (nonatomic, copy) void (^onInstallFinished)(void);
@end

@implementation MintBoxDetailController {
    MBSoapyBackdropView *_backdrop;
    UIView *_titleBar;
    CAGradientLayer *_titleGrad;
    UILabel *_barTitle;
    MBGlossButton *_closeBtn;
    UIScrollView *_scroll;
    UIImageView *_bannerView;
    UIImageView *_iconView;
    UILabel *_titleLabel;
    UILabel *_devLabel;
    UILabel *_metaLabel;
    UILabel *_compatPill;
    UILabel *_portBanner;
    MBGlossCard *_storageCard;
    UILabel *_storageTopLabel;
    UIView *_storageTrack;
    UIView *_storageUsedBar;
    UIView *_storageAppBar;
    UILabel *_storageBottomLabel;
    MBGlossCard *_shotsCard;
    UILabel *_shotsHeader;
    UILabel *_shotsHint;
    UIScrollView *_shotsScroll;
    NSMutableArray<UIButton *> *_shotButtons;
    NSMutableArray<id> *_shotImages; // UIImage or NSNull
    BOOL _shotsHidden;
    UILabel *_appSyncNotice;
    UILabel *_descLabel;
    MBGlossCard *_progressBox;
    UIView *_progTrack;
    UIView *_progFill;
    UILabel *_progPctLabel;
    UILabel *_terminalLabel;
    MBGlossButton *_actionButton;
    MBGlossButton *_shareButton;
    MBGlossButton *_uninstallButton;
    MintBoxInstaller *_installer;
    NSString *_lastSavedPath;
    NSString *_installedVersion;
    BOOL _installed;
    float _progress;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleDefault;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = MBMilkBg();
    _installer = [[MintBoxInstaller alloc] init];
    NSDictionary<NSString *, NSString *> *instMap = [MintBoxCatalog installedAppsVersionMap];
    _installedVersion = self.entry.bundleId.length ? instMap[self.entry.bundleId] : nil;
    _installed = (_installedVersion != nil) || [MintBoxCatalog isAppInstalledWithBundleId:self.entry.bundleId];
    _progress = 0.0f;

    _backdrop = [[MBSoapyBackdropView alloc] initWithFrame:self.view.bounds];
    _backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_backdrop];

    // Classic 90s glossy green window title bar
    _titleBar = [[UIView alloc] initWithFrame:CGRectZero];
    _titleBar.layer.cornerRadius = 11.0;
    _titleBar.clipsToBounds = YES;
    _titleBar.layer.borderWidth = 1.2;
    _titleBar.layer.borderColor = MBGreenDeep().CGColor;
    _titleGrad = [CAGradientLayer layer];
    _titleGrad.colors = @[
        (__bridge id)MBGreenBright().CGColor,
        (__bridge id)MBGreenMain().CGColor
    ];
    _titleGrad.startPoint = CGPointMake(0, 0.5);
    _titleGrad.endPoint = CGPointMake(1, 0.5);
    [_titleBar.layer insertSublayer:_titleGrad atIndex:0];
    [self.view addSubview:_titleBar];

    _barTitle = [[UILabel alloc] init];
    _barTitle.font = [UIFont boldSystemFontOfSize:13.5];
    _barTitle.textColor = [UIColor whiteColor];
    _barTitle.text = [NSString stringWithFormat:@"✦  %@.ipa", self.entry.name];
    _barTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    [_titleBar addSubview:_barTitle];

    _closeBtn = [[MBGlossButton alloc] initWithTitle:@"✕"];
    _closeBtn.primaryStyle = NO;
    [_closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [_titleBar addSubview:_closeBtn];

    _scroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];

    // Soapy white-green hero preview banner + large app picture
    _bannerView = [[UIImageView alloc] init];
    _bannerView.contentMode = UIViewContentModeScaleAspectFill;
    _bannerView.clipsToBounds = YES;
    _bannerView.layer.cornerRadius = 16.0;
    _bannerView.layer.borderWidth = 1.5;
    _bannerView.layer.borderColor = MBMintBorder().CGColor;
    [_scroll addSubview:_bannerView];

    _iconView = [[UIImageView alloc] init];
    _iconView.contentMode = UIViewContentModeScaleAspectFill;
    _iconView.clipsToBounds = YES;
    _iconView.layer.cornerRadius = 18.0;
    _iconView.layer.borderWidth = 2.5;
    _iconView.layer.borderColor = [UIColor whiteColor].CGColor;
    _iconView.backgroundColor = [UIColor whiteColor];
    [_bannerView addSubview:_iconView];

    __weak typeof(self) weakSelf = self;
    UIImage *icon = [MintBoxArt iconForEntry:self.entry completion:^(UIImage *loaded) {
        MintBoxDetailController *s = weakSelf;
        if (!s) return;
        s->_iconView.image = loaded;
        s->_bannerView.image = [MintBoxArt bannerForEntry:s.entry icon:loaded size:s->_bannerView.bounds.size];
    }];
    _iconView.image = icon;

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.font = [UIFont boldSystemFontOfSize:20.0];
    _titleLabel.textColor = MBTextDark();
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    _titleLabel.numberOfLines = 2;
    _titleLabel.text = self.entry.name;
    [_scroll addSubview:_titleLabel];

    _devLabel = [[UILabel alloc] init];
    _devLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightMedium];
    _devLabel.textColor = MBTextSoft();
    _devLabel.textAlignment = NSTextAlignmentCenter;
    _devLabel.text = [NSString stringWithFormat:@"%@  ·  v%@", self.entry.developer, self.entry.version];
    [_scroll addSubview:_devLabel];

    _metaLabel = [[UILabel alloc] init];
    _metaLabel.font = MBMono(10.5);
    _metaLabel.textColor = MBGreenDeep();
    _metaLabel.textAlignment = NSTextAlignmentCenter;
    _metaLabel.text = [NSString stringWithFormat:@"[%@]  [iOS %@+]  [%@]  [%@]",
                       self.entry.categoryBadge, self.entry.minIOS, self.entry.arch, self.entry.sizeText];
    [_scroll addSubview:_metaLabel];

    BOOL compat = [self.entry isCompatibleWithCurrentIOS];
    NSString *devIOS = [[UIDevice currentDevice] systemVersion] ?: @"10.3.3";
    _compatPill = [[UILabel alloc] init];
    _compatPill.font = [UIFont boldSystemFontOfSize:11.0];
    _compatPill.textAlignment = NSTextAlignmentCenter;
    _compatPill.layer.cornerRadius = 9.0;
    _compatPill.clipsToBounds = YES;
    _compatPill.layer.borderWidth = 1.0;
    if (compat) {
        _compatPill.backgroundColor = MBMintSoftBg();
        _compatPill.textColor = MBGreenDeep();
        _compatPill.layer.borderColor = MBMintBorder().CGColor;
        _compatPill.text = [NSString stringWithFormat:@" ✓ Совместимо с вашим iOS %@ ", devIOS];
    } else {
        _compatPill.backgroundColor = MBAmberBg();
        _compatPill.textColor = MBAmberText();
        _compatPill.layer.borderColor = [UIColor colorWithRed:0.92 green:0.74 blue:0.30 alpha:1.0].CGColor;
        _compatPill.text = [NSString stringWithFormat:@" ⚠ Требуется iOS %@+ (у вас iOS %@) ", self.entry.minIOS, devIOS];
    }
    [_scroll addSubview:_compatPill];

    _portBanner = [[UILabel alloc] init];
    _portBanner.font = [UIFont boldSystemFontOfSize:11.0];
    _portBanner.textColor = [UIColor whiteColor];
    _portBanner.backgroundColor = MBGreenMain();
    _portBanner.textAlignment = NSTextAlignmentCenter;
    _portBanner.numberOfLines = 0;
    _portBanner.layer.cornerRadius = 9.0;
    _portBanner.clipsToBounds = YES;
    if (self.entry.isModernPort) {
        _portBanner.text = self.entry.portNote.length
            ? [NSString stringWithFormat:@" ★ ПОРТ ДЛЯ СТАРОГО iPHONE: %@ ", self.entry.portNote]
            : @" ★ ПОРТ НОВОГО ПРИЛОЖЕНИЯ НА iOS 10.3.3 ";
    }
    _portBanner.hidden = !self.entry.isModernPort;
    [_scroll addSubview:_portBanner];

    // Live iPhone Free Storage vs App Size Comparison Card
    _storageCard = [[MBGlossCard alloc] initWithFrame:CGRectZero];
    UITapGestureRecognizer *stTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(storageCardTapped)];
    [_storageCard addGestureRecognizer:stTap];
    [_scroll addSubview:_storageCard];

    _storageTopLabel = [[UILabel alloc] init];
    _storageTopLabel.font = [UIFont boldSystemFontOfSize:10.5];
    _storageTopLabel.textColor = MBTextDark();
    _storageTopLabel.adjustsFontSizeToFitWidth = YES;
    _storageTopLabel.minimumScaleFactor = 0.78;
    [_storageCard addSubview:_storageTopLabel];

    _storageTrack = [[UIView alloc] init];
    _storageTrack.backgroundColor = MBMintSoftBg();
    _storageTrack.layer.cornerRadius = 4.5;
    _storageTrack.layer.borderWidth = 0.8;
    _storageTrack.layer.borderColor = MBMintBorder().CGColor;
    _storageTrack.clipsToBounds = YES;
    [_storageCard addSubview:_storageTrack];

    _storageUsedBar = [[UIView alloc] init];
    _storageUsedBar.backgroundColor = [UIColor colorWithRed:0.62 green:0.74 blue:0.67 alpha:0.90];
    [_storageTrack addSubview:_storageUsedBar];

    _storageAppBar = [[UIView alloc] init];
    _storageAppBar.backgroundColor = MBGreenMain();
    [_storageTrack addSubview:_storageAppBar];

    _storageBottomLabel = [[UILabel alloc] init];
    _storageBottomLabel.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightSemibold];
    _storageBottomLabel.textColor = MBGreenDeep();
    _storageBottomLabel.adjustsFontSizeToFitWidth = YES;
    _storageBottomLabel.minimumScaleFactor = 0.75;
    [_storageCard addSubview:_storageBottomLabel];

    BOOL hasAppSync = [MintBoxCatalog isAppSyncUnifiedInstalled];
    _appSyncNotice = [[UILabel alloc] init];
    _appSyncNotice.font = [UIFont boldSystemFontOfSize:11.0];
    _appSyncNotice.textAlignment = NSTextAlignmentCenter;
    _appSyncNotice.numberOfLines = 0;
    _appSyncNotice.layer.cornerRadius = 10.0;
    _appSyncNotice.clipsToBounds = YES;
    _appSyncNotice.layer.borderWidth = 1.0;
    if (hasAppSync) {
        _appSyncNotice.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.86];
        _appSyncNotice.textColor = MBGreenDeep();
        _appSyncNotice.layer.borderColor = MBMintBorder().CGColor;
        _appSyncNotice.text = @" ● AppSync Unified найден — установка .ipa в 1 клик + Direct JB резерв ";
    } else {
        _appSyncNotice.backgroundColor = MBAmberBg();
        _appSyncNotice.textColor = MBAmberText();
        _appSyncNotice.layer.borderColor = [UIColor colorWithRed:0.92 green:0.74 blue:0.30 alpha:1.0].CGColor;
        _appSyncNotice.text = @" ▲ Рекомендуется AppSync Unified (cydia.akemi.ai)\nВ MintBox 1.2 также есть авто-установка Direct JB ";
    }
    [_scroll addSubview:_appSyncNotice];

    _descLabel = [[UILabel alloc] init];
    _descLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
    _descLabel.textColor = MBTextDark();
    _descLabel.numberOfLines = 0;
    _descLabel.text = self.entry.summary;
    [_scroll addSubview:_descLabel];

    // Real gameplay & app screenshots gallery card ("пониже")
    _shotButtons = [NSMutableArray array];
    _shotImages = [NSMutableArray array];
    _shotsHidden = NO;

    _shotsCard = [[MBGlossCard alloc] initWithFrame:CGRectZero];
    [_scroll addSubview:_shotsCard];

    _shotsHeader = [[UILabel alloc] init];
    _shotsHeader.font = [UIFont boldSystemFontOfSize:12.0];
    _shotsHeader.textColor = MBGreenDeep();
    _shotsHeader.text = @"📸 СКРИНШОТЫ И ГЕЙМПЛЕЙ";
    [_shotsCard addSubview:_shotsHeader];

    _shotsHint = [[UILabel alloc] init];
    _shotsHint.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightMedium];
    _shotsHint.textColor = MBTextSoft();
    _shotsHint.textAlignment = NSTextAlignmentRight;
    _shotsHint.text = @"Загрузка фото...";
    [_shotsCard addSubview:_shotsHint];

    _shotsScroll = [[UIScrollView alloc] init];
    _shotsScroll.showsHorizontalScrollIndicator = NO;
    _shotsScroll.alwaysBounceHorizontal = YES;
    [_shotsCard addSubview:_shotsScroll];

    // Glossy progress card
    _progressBox = [[MBGlossCard alloc] initWithFrame:CGRectZero];
    [_scroll addSubview:_progressBox];

    _progTrack = [[UIView alloc] init];
    _progTrack.backgroundColor = MBMintSoftBg();
    _progTrack.layer.cornerRadius = 6.0;
    _progTrack.layer.borderWidth = 1.0;
    _progTrack.layer.borderColor = MBMintBorder().CGColor;
    _progTrack.clipsToBounds = YES;
    [_progressBox addSubview:_progTrack];

    _progFill = [[UIView alloc] init];
    _progFill.backgroundColor = MBGreenMain();
    _progFill.layer.cornerRadius = 5.0;
    [_progTrack addSubview:_progFill];

    _progPctLabel = [[UILabel alloc] init];
    _progPctLabel.font = MBMono(10.5);
    _progPctLabel.textColor = MBGreenDeep();
    _progPctLabel.textAlignment = NSTextAlignmentRight;
    _progPctLabel.text = @"0%";
    [_progressBox addSubview:_progPctLabel];

    _terminalLabel = [[UILabel alloc] init];
    _terminalLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    _terminalLabel.textColor = MBTextSoft();
    _terminalLabel.numberOfLines = 0;
    _terminalLabel.text = _installed
        ? @"Приложение уже установлено. Можно открыть или переустановить."
        : @"Нажмите кнопку выше — скачивание и установка пройдут в 1 клик (AppSync Unified).";
    [_progressBox addSubview:_terminalLabel];

    _actionButton = [[MBGlossButton alloc] initWithTitle:@"▼ СКАЧАТЬ И УСТАНОВИТЬ (1 КЛИК)"];
    _actionButton.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
    _actionButton.primaryStyle = YES;
    [_actionButton addTarget:self action:@selector(actionTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_actionButton];

    _shareButton = [[MBGlossButton alloc] initWithTitle:@"💾 ПОДЕЛИТЬСЯ / FILZA"];
    _shareButton.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    _shareButton.primaryStyle = NO;
    [_shareButton addTarget:self action:@selector(secondaryTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_shareButton];

    _uninstallButton = [[MBGlossButton alloc] initWithTitle:@"🗑 УДАЛИТЬ"];
    _uninstallButton.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    _uninstallButton.customTopColor = [UIColor colorWithRed:0.95 green:0.46 blue:0.46 alpha:1.0];
    _uninstallButton.customBottomColor = MBDanger();
    _uninstallButton.primaryStyle = YES;
    [_uninstallButton addTarget:self action:@selector(uninstallTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:_uninstallButton];

    [self refreshButtons];
    [self refreshStorageComparison];
    [self loadScreenshots];
}

- (void)refreshStorageComparison {
    uint64_t freeB  = [MintBoxCatalog deviceFreeDiskBytes];
    uint64_t totalB = [MintBoxCatalog deviceTotalDiskBytes];
    double freeMB   = (double)freeB / (1024.0 * 1024.0);
    double totalMB  = MAX(1.0, (double)totalB / (1024.0 * 1024.0));
    double appMB    = self.entry.sizeMB;
    double needMB   = [MintBoxCatalog estimatedInstallMBForEntry:self.entry];

    NSString *freeStr = [MintBoxCatalog formatBytes:freeB];
    NSString *appStr  = self.entry.sizeText.length ? self.entry.sizeText : @"?";

    if (appMB > 0.0) {
        NSString *needStr = [MintBoxCatalog formatBytes:(uint64_t)(needMB * 1024.0 * 1024.0)];
        _storageTopLabel.text = [NSString stringWithFormat:@"📦 Размер: %@ (нужно ~%@)  ·  💾 Свободно: %@", appStr, needStr, freeStr];
    } else {
        _storageTopLabel.text = [NSString stringWithFormat:@"📦 Размер: %@  ·  💾 Свободно на iPhone: %@", appStr, freeStr];
    }

    if (_installed) {
        _storageAppBar.backgroundColor = [UIColor colorWithRed:0.10 green:0.52 blue:0.78 alpha:1.0];
        _storageBottomLabel.textColor = MBGreenDeep();
        _storageBottomLabel.text = [NSString stringWithFormat:@"✓ Уже установлено · на iPhone свободно %@ из %@", freeStr, [MintBoxCatalog formatBytes:totalB]];
    } else if (appMB > 0.0 && needMB > freeMB) {
        double missingMB = needMB - freeMB;
        _storageAppBar.backgroundColor = MBDanger();
        _storageBottomLabel.textColor = MBDanger();
        _storageBottomLabel.text = [NSString stringWithFormat:@"⚠ Мало памяти! Не хватает ~%@ (тап — очистить кэш)", [MintBoxCatalog formatBytes:(uint64_t)(missingMB * 1024.0 * 1024.0)]];
    } else if (appMB > 0.0) {
        double remainMB = MAX(0.0, freeMB - appMB);
        double pctFree = (freeMB > 0.1) ? MIN(100.0, (needMB / freeMB) * 100.0) : 0.0;
        BOOL tight = (pctFree >= 65.0 || remainMB < 250.0);
        _storageAppBar.backgroundColor = tight ? [UIColor colorWithRed:0.86 green:0.58 blue:0.12 alpha:1.0] : MBGreenMain();
        _storageBottomLabel.textColor = tight ? MBAmberText() : MBGreenDeep();
        NSString *remStr = [MintBoxCatalog formatBytes:(uint64_t)(remainMB * 1024.0 * 1024.0)];
        _storageBottomLabel.text = [NSString stringWithFormat:@"✓ Поместится · после установки останется ~%@ (%.0f%% своб.)", remStr, pctFree];
    } else {
        _storageAppBar.backgroundColor = MBGreenMain();
        _storageBottomLabel.textColor = MBGreenDeep();
        _storageBottomLabel.text = [NSString stringWithFormat:@"💾 Свободно %@ из %@", freeStr, [MintBoxCatalog formatBytes:totalB]];
    }

    CGFloat tw = _storageTrack.bounds.size.width;
    if (tw > 10.0) {
        double usedMB = MAX(0.0, totalMB - freeMB);
        CGFloat usedFrac = (CGFloat)MIN(1.0, MAX(0.0, usedMB / totalMB));
        CGFloat appFrac  = (appMB > 0.0) ? (CGFloat)MIN(1.0 - usedFrac, MAX(0.03, needMB / totalMB)) : 0.0;
        _storageUsedBar.frame = CGRectMake(0, 0, floor(tw * usedFrac), _storageTrack.bounds.size.height);
        _storageAppBar.frame  = CGRectMake(CGRectGetMaxX(_storageUsedBar.frame), 0, floor(tw * appFrac), _storageTrack.bounds.size.height);
    }
}

- (void)storageCardTapped {
    uint64_t freeB  = [MintBoxCatalog deviceFreeDiskBytes];
    uint64_t totalB = [MintBoxCatalog deviceTotalDiskBytes];
    uint64_t cacheB = [MintBoxCatalog mintBoxCacheBytes];
    NSString *msg = [NSString stringWithFormat:@"Свободно на iPhone: %@ из %@\nКэш MintBox (иконки, скриншоты, temp): %@",
                     [MintBoxCatalog formatBytes:freeB],
                     [MintBoxCatalog formatBytes:totalB],
                     [MintBoxCatalog formatBytes:cacheB]];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"💾 Память iPhone" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"🧹 Очистить кэш MintBox" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [MintBoxCatalog clearMintBoxCache];
        [self refreshStorageComparison];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)loadScreenshots {
    __weak typeof(self) weakSelf = self;
    [MintBoxArt screenshotURLsForEntry:self.entry completion:^(NSArray<NSString *> *urls) {
        MintBoxDetailController *s = weakSelf;
        if (!s) return;
        if (urls.count == 0) {
            s->_shotsHidden = YES;
            s->_shotsCard.hidden = YES;
            [s.view setNeedsLayout];
            return;
        }
        s->_shotsHidden = NO;
        s->_shotsCard.hidden = NO;
        s->_shotsHint.text = [NSString stringWithFormat:@"%lu фото · тап = зум", (unsigned long)urls.count];

        for (UIButton *oldBtn in s->_shotButtons) [oldBtn removeFromSuperview];
        [s->_shotButtons removeAllObjects];
        [s->_shotImages removeAllObjects];

        for (NSUInteger i = 0; i < urls.count; i++) {
            [s->_shotImages addObject:[NSNull null]];
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.tag = (NSInteger)i;
            b.backgroundColor = MBMintSoftBg();
            b.layer.cornerRadius = 10.0;
            b.layer.borderWidth = 1.0;
            b.layer.borderColor = MBMintBorder().CGColor;
            b.clipsToBounds = YES;
            b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentFill;
            b.contentVerticalAlignment = UIControlContentVerticalAlignmentFill;
            b.imageView.contentMode = UIViewContentModeScaleAspectFill;
            [b setTitle:@"⏳" forState:UIControlStateNormal];
            [b setTitleColor:MBTextSoft() forState:UIControlStateNormal];
            b.titleLabel.font = [UIFont systemFontOfSize:18.0];
            [b addTarget:s action:@selector(screenshotTapped:) forControlEvents:UIControlEventTouchUpInside];
            [s->_shotsScroll addSubview:b];
            [s->_shotButtons addObject:b];

            NSString *ckey = [NSString stringWithFormat:@"%@_%lu", s.entry.entryId ?: @"app", (unsigned long)i];
            [MintBoxArt loadScreenshotFromURL:urls[i] cacheKey:ckey completion:^(UIImage *img) {
                MintBoxDetailController *ss = weakSelf;
                if (!ss || i >= ss->_shotButtons.count) return;
                if (img) {
                    ss->_shotImages[i] = img;
                    UIButton *btn = ss->_shotButtons[i];
                    [btn setTitle:nil forState:UIControlStateNormal];
                    [btn setImage:img forState:UIControlStateNormal];
                    [ss layoutScreenshotStrip];
                } else {
                    UIButton *btn = ss->_shotButtons[i];
                    btn.hidden = YES;
                    [ss layoutScreenshotStrip];
                }
            }];
        }
        [s layoutScreenshotStrip];
        [s.view setNeedsLayout];
    }];
}

- (void)layoutScreenshotStrip {
    if (_shotsHidden || _shotButtons.count == 0) return;
    CGFloat stripH = 172.0;
    CGFloat x = 10.0;
    NSUInteger visibleCount = 0;
    for (NSUInteger i = 0; i < _shotButtons.count; i++) {
        UIButton *b = _shotButtons[i];
        if (b.hidden) continue;
        visibleCount++;
        CGFloat itemW = 112.0;
        id raw = (i < _shotImages.count) ? _shotImages[i] : nil;
        if ([raw isKindOfClass:[UIImage class]]) {
            UIImage *im = (UIImage *)raw;
            if (im.size.height > 1.0) {
                CGFloat aspect = im.size.width / im.size.height;
                itemW = floor(stripH * aspect);
                itemW = MAX(92.0, MIN(252.0, itemW));
            }
        }
        b.frame = CGRectMake(x, 0, itemW, stripH);
        x += itemW + 8.0;
    }
    if (visibleCount == 0) {
        _shotsHidden = YES;
        _shotsCard.hidden = YES;
        [self.view setNeedsLayout];
        return;
    }
    _shotsScroll.contentSize = CGSizeMake(x + 2.0, stripH);
}

- (void)screenshotTapped:(UIButton *)sender {
    NSMutableArray<UIImage *> *loaded = [NSMutableArray array];
    NSInteger mappedIdx = 0;
    for (NSUInteger i = 0; i < _shotImages.count; i++) {
        id item = _shotImages[i];
        if ([item isKindOfClass:[UIImage class]]) {
            if ((NSInteger)i == sender.tag) mappedIdx = (NSInteger)loaded.count;
            [loaded addObject:(UIImage *)item];
        }
    }
    if (loaded.count == 0) return;
    MBScreenshotViewerController *viewer = [[MBScreenshotViewerController alloc] init];
    viewer.images = [loaded copy];
    viewer.appTitle = self.entry.name;
    viewer.startIndex = mappedIdx;
    viewer.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:viewer animated:YES completion:nil];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    CGFloat top = 22.0;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wpartial-availability"
    if ([self.view respondsToSelector:NSSelectorFromString(@"safeAreaInsets")]) {
        top = MAX(22.0, self.view.safeAreaInsets.top + 2.0);
    }
#pragma clang diagnostic pop

    _titleBar.frame = CGRectMake(10, top, W - 20, 38);
    _titleGrad.frame = _titleBar.bounds;
    _barTitle.frame = CGRectMake(12, 0, _titleBar.bounds.size.width - 54, 38);
    _closeBtn.frame = CGRectMake(_titleBar.bounds.size.width - 36, 4, 30, 30);

    CGFloat sy = CGRectGetMaxY(_titleBar.frame) + 8;
    _scroll.frame = CGRectMake(0, sy, W, H - sy);

    CGFloat pad = 12.0;
    CGFloat cw = W - pad * 2.0;
    CGFloat y = 4.0;

    _bannerView.frame = CGRectMake(pad, y, cw, 112.0);
    _iconView.frame = CGRectMake((cw - 80.0) / 2.0, 16.0, 80.0, 80.0);
    _bannerView.image = [MintBoxArt bannerForEntry:self.entry icon:_iconView.image size:_bannerView.bounds.size];
    y = CGRectGetMaxY(_bannerView.frame) + 8.0;

    CGSize tSz = [_titleLabel sizeThatFits:CGSizeMake(cw, 70)];
    _titleLabel.frame = CGRectMake(pad, y, cw, MAX(24, tSz.height));
    y = CGRectGetMaxY(_titleLabel.frame) + 2.0;

    _devLabel.frame = CGRectMake(pad, y, cw, 17.0);
    y = CGRectGetMaxY(_devLabel.frame) + 4.0;

    _metaLabel.frame = CGRectMake(pad, y, cw, 16.0);
    y = CGRectGetMaxY(_metaLabel.frame) + 7.0;

    _compatPill.frame = CGRectMake(pad, y, cw, 25.0);
    y = CGRectGetMaxY(_compatPill.frame) + 6.0;

    if (!_portBanner.hidden) {
        CGSize pSz = [_portBanner sizeThatFits:CGSizeMake(cw - 14, 70)];
        _portBanner.frame = CGRectMake(pad, y, cw, MAX(24.0, pSz.height + 8.0));
        y = CGRectGetMaxY(_portBanner.frame) + 7.0;
    }

    // Visual Storage Comparison Card (App Size vs iPhone Free Space)
    _storageCard.frame = CGRectMake(pad, y, cw, 56.0);
    _storageTopLabel.frame = CGRectMake(10, 6, cw - 20, 15.0);
    _storageTrack.frame = CGRectMake(10, 24, cw - 20, 9.0);
    _storageBottomLabel.frame = CGRectMake(10, 36, cw - 20, 14.0);
    [self refreshStorageComparison];
    y = CGRectGetMaxY(_storageCard.frame) + 8.0;

    // Primary Download / Open action right below header
    _actionButton.frame = CGRectMake(pad, y, cw, 46.0);
    y = CGRectGetMaxY(_actionButton.frame) + 8.0;

    if (!_shareButton.hidden && !_uninstallButton.hidden) {
        CGFloat halfW = (cw - 8.0) / 2.0;
        _shareButton.frame = CGRectMake(pad, y, halfW, 36.0);
        _uninstallButton.frame = CGRectMake(pad + halfW + 8.0, y, halfW, 36.0);
        y = CGRectGetMaxY(_shareButton.frame) + 8.0;
    } else if (!_shareButton.hidden) {
        _shareButton.frame = CGRectMake(pad, y, cw, 36.0);
        y = CGRectGetMaxY(_shareButton.frame) + 8.0;
    }

    // Compact download progress & status card
    CGSize logSz = [_terminalLabel sizeThatFits:CGSizeMake(cw - 24, 140)];
    CGFloat boxH = 34.0 + MAX(24.0, logSz.height + 8.0);
    _progressBox.frame = CGRectMake(pad, y, cw, boxH);
    CGFloat trackW = cw - 68.0;
    _progTrack.frame = CGRectMake(12, 10, trackW, 13);
    _progFill.frame = CGRectMake(0, 0, trackW * _progress, 13);
    _progPctLabel.frame = CGRectMake(cw - 52, 8, 40, 17);
    _terminalLabel.frame = CGRectMake(12, 28, cw - 24, MAX(22.0, logSz.height + 4.0));
    y = CGRectGetMaxY(_progressBox.frame) + 10.0;

    // Real gameplay & app screenshots carousel directly below ("пониже")
    if (!_shotsHidden) {
        CGFloat shotsCardH = 212.0;
        _shotsCard.frame = CGRectMake(pad, y, cw, shotsCardH);
        _shotsHeader.frame = CGRectMake(10, 8, cw - 122, 18);
        _shotsHint.frame = CGRectMake(cw - 116, 8, 106, 18);
        _shotsScroll.frame = CGRectMake(0, 30, cw, 174);
        [self layoutScreenshotStrip];
        y = CGRectGetMaxY(_shotsCard.frame) + 10.0;
    }

    CGSize dSz = [_descLabel sizeThatFits:CGSizeMake(cw, 400)];
    _descLabel.frame = CGRectMake(pad, y, cw, MAX(32.0, dSz.height + 4.0));
    y = CGRectGetMaxY(_descLabel.frame) + 10.0;

    CGSize aSz = [_appSyncNotice sizeThatFits:CGSizeMake(cw - 14, 80)];
    _appSyncNotice.frame = CGRectMake(pad, y, cw, MAX(30.0, aSz.height + 10.0));
    y = CGRectGetMaxY(_appSyncNotice.frame) + 18.0;

    _scroll.contentSize = CGSizeMake(W, y);
}

- (void)refreshButtons {
    _actionButton.customTopColor = nil;
    _actionButton.customBottomColor = nil;
    if (_installer.isBusy) {
        _actionButton.customTopColor = [UIColor colorWithRed:0.95 green:0.42 blue:0.42 alpha:1.0];
        _actionButton.customBottomColor = MBDanger();
        _actionButton.primaryStyle = YES;
        [_actionButton setTitle:@"✕ ОТМЕНИТЬ ЗАГРУЗКУ" forState:UIControlStateNormal];
        _shareButton.hidden = YES;
        _uninstallButton.hidden = YES;
    } else if (_installed && self.entry.bundleId.length) {
        BOOL hasUpd = self.entry.isModernPort && [MintBoxCatalog isVersion:self.entry.version newerThan:_installedVersion];
        if (hasUpd) {
            _actionButton.customTopColor = [UIColor colorWithRed:0.12 green:0.64 blue:0.90 alpha:1.0];
            _actionButton.customBottomColor = [UIColor colorWithRed:0.07 green:0.44 blue:0.74 alpha:1.0];
            _actionButton.primaryStyle = YES;
            [_actionButton setTitle:[NSString stringWithFormat:@"↑ ОБНОВИТЬ (v%@ → v%@)", _installedVersion, self.entry.version] forState:UIControlStateNormal];
            _shareButton.hidden = NO;
            _uninstallButton.hidden = NO;
            [_shareButton setTitle:@"▶ ОТКРЫТЬ" forState:UIControlStateNormal];
        } else {
            _actionButton.primaryStyle = YES;
            [_actionButton setTitle:@"▶ ОТКРЫТЬ ПРИЛОЖЕНИЕ" forState:UIControlStateNormal];
            _shareButton.hidden = NO;
            _uninstallButton.hidden = NO;
            [_shareButton setTitle:@"↻ ПЕРЕУСТАНОВИТЬ" forState:UIControlStateNormal];
        }
    } else {
        _actionButton.primaryStyle = YES;
        [_actionButton setTitle:@"▼ СКАЧАТЬ И УСТАНОВИТЬ (1 КЛИК)" forState:UIControlStateNormal];
        _shareButton.hidden = (_lastSavedPath.length == 0);
        _uninstallButton.hidden = YES;
        if (!_shareButton.hidden) {
            [_shareButton setTitle:@"💾 ОТКРЫТЬ .IPA В FILZA / ПОДЕЛИТЬСЯ" forState:UIControlStateNormal];
        }
    }
    [self.view setNeedsLayout];
}

- (void)startDownloadFlow {
    _lastSavedPath = nil;
    _progress = 0.02f;
    _progPctLabel.text = @"0%";
    _terminalLabel.textColor = MBGreenDeep();
    _terminalLabel.text = @"Подключение к серверу...";

    __weak typeof(self) weakSelf = self;
    [_installer downloadAndInstallURL:self.entry.ipaURL
                              entryId:self.entry.entryId
                             bundleId:self.entry.bundleId
                             progress:^(float progress, int64_t written, int64_t total, NSString *statusLine) {
        MintBoxDetailController *s = weakSelf;
        if (!s) return;
        s->_progress = progress;
        s->_progPctLabel.text = [NSString stringWithFormat:@"%d%%", (int)lroundf(progress * 100.0f)];
        s->_terminalLabel.text = statusLine;
        [s.view setNeedsLayout];
    } completion:^(BOOL success, NSString *savedPath, NSString *message) {
        MintBoxDetailController *s = weakSelf;
        if (!s) return;
        s->_lastSavedPath = savedPath;
        if (success) {
            s->_installed = YES;
            s->_installedVersion = s.entry.version ?: @"";
            s->_progress = 1.0f;
            s->_progPctLabel.text = @"100%";
            s->_terminalLabel.textColor = MBGreenDeep();
            s->_terminalLabel.text = message;
            if (s.onInstallFinished) s.onInstallFinished();
        } else {
            s->_terminalLabel.textColor = MBAmberText();
            s->_terminalLabel.text = message;
        }
        [s refreshButtons];
        [s refreshStorageComparison];
    }];
    [self refreshButtons];
}

- (void)checkSpaceAndStartDownload {
    uint64_t freeB = [MintBoxCatalog deviceFreeDiskBytes];
    double freeMB  = (double)freeB / (1024.0 * 1024.0);
    double needMB  = [MintBoxCatalog estimatedInstallMBForEntry:self.entry];
    if (self.entry.sizeMB > 0.0 && needMB > freeMB) {
        NSString *msg = [NSString stringWithFormat:@"«%@» весит %@ (для скачивания и распаковки нужно ~%@), а на вашем iPhone свободно %@.\n\nПриложение может не поместиться. Освободите место или очистите кэш MintBox.",
                         self.entry.name,
                         self.entry.sizeText,
                         [MintBoxCatalog formatBytes:(uint64_t)(needMB * 1024.0 * 1024.0)],
                         [MintBoxCatalog formatBytes:freeB]];
        UIAlertController *warn = [UIAlertController alertControllerWithTitle:@"⚠ Мало памяти на iPhone"
                                                                      message:msg
                                                               preferredStyle:UIAlertControllerStyleAlert];
        [warn addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
        [warn addAction:[UIAlertAction actionWithTitle:@"🧹 Очистить кэш MintBox" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [MintBoxCatalog clearMintBoxCache];
            [self refreshStorageComparison];
        }]];
        [warn addAction:[UIAlertAction actionWithTitle:@"Всё равно скачать" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [self startDownloadFlow];
        }]];
        [self presentViewController:warn animated:YES completion:nil];
        return;
    }
    [self startDownloadFlow];
}

- (void)actionTapped {
    if (_installer.isBusy) {
        [_installer cancelCurrentTask];
        _terminalLabel.textColor = MBAmberText();
        _terminalLabel.text = @"Загрузка остановлена.";
        [self refreshButtons];
        return;
    }
    if (_installed && self.entry.bundleId.length) {
        BOOL hasUpd = self.entry.isModernPort && [MintBoxCatalog isVersion:self.entry.version newerThan:_installedVersion];
        if (hasUpd) {
            [self checkSpaceAndStartDownload];
            return;
        }
        if (![MintBoxInstaller launchBundleId:self.entry.bundleId]) {
            _terminalLabel.textColor = MBAmberText();
            _terminalLabel.text = @"Откройте приложение с рабочего стола.";
        }
        return;
    }
    if (![self.entry isCompatibleWithCurrentIOS]) {
        NSString *devIOS = [[UIDevice currentDevice] systemVersion] ?: @"10.3.3";
        UIAlertController *warn = [UIAlertController alertControllerWithTitle:@"Несовместимая версия iOS"
                                                                      message:[NSString stringWithFormat:@"Это приложение требует iOS %@+, а на вашем iPhone установлен iOS %@.\n\nПопробуйте приложения с зелёным значком «iOS 10 ✓» — или всё равно скачать .ipa?", self.entry.minIOS, devIOS]
                                                               preferredStyle:UIAlertControllerStyleAlert];
        [warn addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
        [warn addAction:[UIAlertAction actionWithTitle:@"Всё равно скачать" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self checkSpaceAndStartDownload];
        }]];
        [self presentViewController:warn animated:YES completion:nil];
        return;
    }
    [self checkSpaceAndStartDownload];
}

- (void)secondaryTapped {
    if (_installed) {
        BOOL hasUpd = self.entry.isModernPort && [MintBoxCatalog isVersion:self.entry.version newerThan:_installedVersion];
        if (hasUpd) {
            if (![MintBoxInstaller launchBundleId:self.entry.bundleId]) {
                _terminalLabel.textColor = MBAmberText();
                _terminalLabel.text = @"Откройте приложение с рабочего стола.";
            }
            return;
        }
        [self checkSpaceAndStartDownload];
        return;
    }
    if (_lastSavedPath.length && [[NSFileManager defaultManager] fileExistsAtPath:_lastSavedPath]) {
        NSURL *u = [NSURL fileURLWithPath:_lastSavedPath];
        UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:@[u] applicationActivities:nil];
        [self presentViewController:av animated:YES completion:nil];
    }
}

- (void)uninstallTapped {
    if (!_installed || !self.entry.bundleId.length) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Удалить приложение?"
                                                                message:[NSString stringWithFormat:@"Удалить «%@» с устройства?", self.entry.name]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Удалить" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        self->_terminalLabel.textColor = MBGreenDeep();
        self->_terminalLabel.text = @"> Удаление и обновление иконок...";
        self->_uninstallButton.enabled = NO;
        __weak typeof(self) weakSelf = self;
        [MintBoxInstaller uninstallBundleId:self.entry.bundleId completion:^(BOOL ok, NSString *msg) {
            MintBoxDetailController *s = weakSelf;
            if (!s) return;
            s->_uninstallButton.enabled = YES;
            if (ok) {
                s->_installed = NO;
                s->_installedVersion = nil;
                s->_progress = 0.0f;
                s->_progPctLabel.text = @"0%";
                s->_terminalLabel.textColor = MBGreenDeep();
                if (s.onInstallFinished) s.onInstallFinished();
            } else {
                s->_terminalLabel.textColor = MBAmberText();
            }
            s->_terminalLabel.text = msg;
            [s refreshButtons];
            [s refreshStorageComparison];
        }];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)closeTapped {
    if (_installer.isBusy) [_installer cancelCurrentTask];
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - App Catalog Cell (White & Green Glossy 90s Card)

@interface MintBoxAppCell : UITableViewCell
@property (nonatomic, strong) MBGlossCard *card;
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
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = [[MBGlossCard alloc] initWithFrame:CGRectZero];
        [self.contentView addSubview:_card];

        _artView = [[UIImageView alloc] init];
        _artView.contentMode = UIViewContentModeScaleAspectFill;
        _artView.clipsToBounds = YES;
        _artView.layer.cornerRadius = 13.5;
        _artView.layer.borderWidth = 0.8;
        _artView.layer.borderColor = [UIColor colorWithRed:0.18 green:0.54 blue:0.34 alpha:0.28].CGColor;
        _artView.backgroundColor = [UIColor whiteColor];
        [_card addSubview:_artView];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.font = [UIFont boldSystemFontOfSize:14.0];
        _nameLabel.textColor = MBTextDark();
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_card addSubview:_nameLabel];

        _badgeLabel = [[UILabel alloc] init];
        _badgeLabel.font = [UIFont boldSystemFontOfSize:8.5];
        _badgeLabel.textColor = [UIColor whiteColor];
        _badgeLabel.backgroundColor = MBGreenMain();
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.layer.cornerRadius = 6.0;
        _badgeLabel.clipsToBounds = YES;
        [_card addSubview:_badgeLabel];

        _subLabel = [[UILabel alloc] init];
        _subLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightRegular];
        _subLabel.textColor = MBTextSoft();
        _subLabel.numberOfLines = 2;
        _subLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_card addSubview:_subLabel];

        _metaLabel = [[UILabel alloc] init];
        _metaLabel.font = MBMono(9.5);
        _metaLabel.textColor = MBGreenDeep();
        _metaLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_card addSubview:_metaLabel];

        _arrowLabel = [[UILabel alloc] init];
        _arrowLabel.font = [UIFont boldSystemFontOfSize:9.5];
        _arrowLabel.textColor = MBGreenDeep();
        _arrowLabel.backgroundColor = MBMintSoftBg();
        _arrowLabel.textAlignment = NSTextAlignmentCenter;
        _arrowLabel.layer.cornerRadius = 11.0;
        _arrowLabel.layer.borderWidth = 1.0;
        _arrowLabel.layer.borderColor = MBMintBorder().CGColor;
        _arrowLabel.clipsToBounds = YES;
        _arrowLabel.text = @"СКАЧАТЬ";
        [_card addSubview:_arrowLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.contentView.bounds.size.width;
    CGFloat H = self.contentView.bounds.size.height;
    _card.frame = CGRectMake(8, 3.5, W - 16, H - 7);

    CGFloat cw = _card.bounds.size.width;
    CGFloat ch = _card.bounds.size.height;

    // Column 1: Pixel-aligned 60x60 authentic iOS App Store icon
    _artView.frame = CGRectMake(9, (ch - 60.0) / 2.0, 60.0, 60.0);

    // Column 3: Ruler-straight right column (64pt wide: category pill + GET/OPEN button)
    CGFloat rightW = 64.0;
    CGFloat rx = cw - rightW - 8.0;
    _badgeLabel.frame = CGRectMake(rx, 13.0, rightW, 18.0);
    _arrowLabel.frame = CGRectMake(rx, 37.0, rightW, 24.0);

    // Column 2: Clean middle column strictly aligned between icon & right action column
    CGFloat tx = 79.0;
    CGFloat tw = MAX(80.0, rx - tx - 8.0);
    _nameLabel.frame = CGRectMake(tx, 9.0, tw, 18.0);
    _subLabel.frame = CGRectMake(tx, 28.0, tw, 28.0);
    _metaLabel.frame = CGRectMake(tx, 58.0, tw, 13.0);
}

@end

#pragma mark - Main Store View Controller

@interface MintBoxStoreViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@end

@implementation MintBoxStoreViewController {
    MBSoapyBackdropView *_backdrop;
    UIView *_headerView;
    CAGradientLayer *_headerGrad;
    UILabel *_logoLabel;
    UILabel *_subHeaderLabel;
    MBGlossButton *_addURLBtn;
    MBGlossButton *_refreshBtn;

    UIButton *_appSyncBanner;
    UITextField *_searchField;
    NSArray<MBGlossButton *> *_tabButtons;
    NSArray<NSString *> *_tabKeys;
    NSInteger _selectedTab;
    MBGlossButton *_iosFilterBtn;
    MBGlossButton *_sortBtn;
    NSInteger _sortMode; // 0=Top, 1=A-Z, 2=Size
    BOOL _onlyCompatibleIOS;

    UITableView *_tableView;
    UILabel *_emptyLabel;
    UIButton *_footerStatusBtn;
    double _cachedFreeMB;
    MBGlossButton *_topBtn;
    dispatch_queue_t _filterQueue;
    NSInteger _filterGen;

    NSDictionary<NSString *, NSString *> *_installedVersions;
    NSArray<MintBoxEntry *> *_allEntries;
    NSArray<MintBoxEntry *> *_filteredEntries;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleDefault;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = MBMilkBg();

    _tabKeys = @[ @"all", @"installed", @"ports", @"games", @"social", @"tools" ];
    _selectedTab = 0;
    _onlyCompatibleIOS = YES;
    _filterQueue = dispatch_queue_create("com.cocxace.mintbox.filter", DISPATCH_QUEUE_SERIAL);
    _installedVersions = @{};
    _allEntries = @[];
    _filteredEntries = @[];

    [self buildUI];
    [self refreshAppSyncBanner];
    [self refreshStorageFooterWithNote:@"Загрузка каталога 4600+ приложений..."];

    __weak typeof(self) weakSelf = self;
    [MintBoxCatalog loadLocalCatalogAsync:^(NSArray<MintBoxEntry *> *entries) {
        MintBoxStoreViewController *s = weakSelf;
        if (!s) return;
        s->_allEntries = entries ?: @[];
        [s refreshInstalledMapAndFilter:YES];
        [s syncRemoteCatalogSilent:YES];
        CocxaceLog(@"MintBox", @"info", @"app_open", @"MintBox 95 v1.10.0 opened (localApps=%lu appSync=%d ios=%@)",
                   (unsigned long)s->_allEntries.count,
                   (int)[MintBoxCatalog isAppSyncUnifiedInstalled],
                   [[UIDevice currentDevice] systemVersion]);
    }];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshAppSyncBanner];
    [self refreshStorageFooterWithNote:nil];
    [self refreshInstalledMapAndFilter:(_selectedTab == 1)];
}

- (void)refreshInstalledMapAndFilter:(BOOL)refilter {
    NSArray<MintBoxEntry *> *entriesSnap = _allEntries;
    __weak typeof(self) weakSelf = self;
    dispatch_async(_filterQueue, ^{
        NSDictionary<NSString *, NSString *> *map = [MintBoxCatalog installedAppsVersionMap];
        NSMutableSet<NSString *> *matchedBids = [NSMutableSet set];
        for (MintBoxEntry *e in entriesSnap) {
            if (e.bundleId.length && map[e.bundleId] != nil) {
                [matchedBids addObject:e.bundleId];
            }
        }
        NSUInteger count = matchedBids.count;
        dispatch_async(dispatch_get_main_queue(), ^{
            MintBoxStoreViewController *s = weakSelf;
            if (!s) return;
            s->_installedVersions = map ?: @{};
            if (s->_tabButtons.count > 1) {
                NSString *lbl = (count > 0)
                    ? [NSString stringWithFormat:@"✓МОИ(%lu)", (unsigned long)count]
                    : @"✓ МОИ";
                [s->_tabButtons[1] setTitle:lbl forState:UIControlStateNormal];
            }
            if (refilter) {
                [s applyFilter];
            } else {
                [s->_tableView reloadData];
            }
        });
    });
}

- (void)buildUI {
    _backdrop = [[MBSoapyBackdropView alloc] initWithFrame:self.view.bounds];
    _backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_backdrop];

    // Glossy 90s emerald gradient header bar
    _headerView = [[UIView alloc] init];
    _headerView.layer.cornerRadius = 13.0;
    _headerView.clipsToBounds = YES;
    _headerView.layer.borderWidth = 1.2;
    _headerView.layer.borderColor = MBGreenDeep().CGColor;
    _headerGrad = [CAGradientLayer layer];
    _headerGrad.colors = @[ (__bridge id)MBGreenBright().CGColor, (__bridge id)MBGreenMain().CGColor ];
    _headerGrad.startPoint = CGPointMake(0.0, 0.0);
    _headerGrad.endPoint = CGPointMake(1.0, 1.0);
    [_headerView.layer insertSublayer:_headerGrad atIndex:0];
    [self.view addSubview:_headerView];

    _logoLabel = [[UILabel alloc] init];
    _logoLabel.font = [UIFont boldSystemFontOfSize:17.0];
    _logoLabel.textColor = [UIColor whiteColor];
    _logoLabel.text = @"✦ MINTBOX '95 v1.10";
    [_headerView addSubview:_logoLabel];

    _subHeaderLabel = [[UILabel alloc] init];
    _subHeaderLabel.font = [UIFont systemFontOfSize:9.5 weight:UIFontWeightSemibold];
    _subHeaderLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.90];
    _subHeaderLabel.text = @"LEGACY APP STORE · 4687 APPS · TURBO DL";
    [_headerView addSubview:_subHeaderLabel];

    _addURLBtn = [[MBGlossButton alloc] initWithTitle:@"+IPA"];
    _addURLBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.0];
    [_addURLBtn addTarget:self action:@selector(openCustomURLPrompt) forControlEvents:UIControlEventTouchUpInside];
    [_headerView addSubview:_addURLBtn];

    _refreshBtn = [[MBGlossButton alloc] initWithTitle:@"↻"];
    _refreshBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
    [_refreshBtn addTarget:self action:@selector(refreshTapped) forControlEvents:UIControlEventTouchUpInside];
    [_headerView addSubview:_refreshBtn];

    // AppSync Unified notice pill
    _appSyncBanner = [UIButton buttonWithType:UIButtonTypeCustom];
    _appSyncBanner.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.88];
    _appSyncBanner.layer.cornerRadius = 10.0;
    _appSyncBanner.layer.borderWidth = 1.2;
    _appSyncBanner.titleLabel.font = [UIFont boldSystemFontOfSize:10.5];
    _appSyncBanner.titleLabel.numberOfLines = 2;
    _appSyncBanner.titleLabel.textAlignment = NSTextAlignmentCenter;
    _appSyncBanner.contentEdgeInsets = UIEdgeInsetsMake(4, 8, 4, 8);
    [_appSyncBanner addTarget:self action:@selector(showAppSyncInfo) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_appSyncBanner];

    // Search + iOS compatibility toggle row
    _searchField = [[UITextField alloc] init];
    _searchField.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.92];
    _searchField.layer.cornerRadius = 10.0;
    _searchField.layer.borderWidth = 1.2;
    _searchField.layer.borderColor = MBMintBorder().CGColor;
    _searchField.font = [UIFont systemFontOfSize:12.5];
    _searchField.textColor = MBTextDark();
    _searchField.tintColor = MBGreenMain();
    _searchField.returnKeyType = UIReturnKeySearch;
    _searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    _searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    _searchField.delegate = self;
    _searchField.placeholder = @" Поиск игр, портов, утилит...";
    _searchField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 30)];
    _searchField.leftViewMode = UITextFieldViewModeAlways;
    [_searchField addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged];
    [self.view addSubview:_searchField];

    NSString *iosShort = [[UIDevice currentDevice] systemVersion] ?: @"10.3";
    if (iosShort.length > 4) iosShort = [iosShort substringToIndex:4];
    _iosFilterBtn = [[MBGlossButton alloc] initWithTitle:[NSString stringWithFormat:@"✓ iOS %@", iosShort]];
    _iosFilterBtn.titleLabel.font = [UIFont boldSystemFontOfSize:10.0];
    _iosFilterBtn.primaryStyle = _onlyCompatibleIOS;
    [_iosFilterBtn addTarget:self action:@selector(toggleIOSFilter) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_iosFilterBtn];

    _sortMode = 0;
    _sortBtn = [[MBGlossButton alloc] initWithTitle:@"★Топ"];
    _sortBtn.titleLabel.font = [UIFont boldSystemFontOfSize:9.5];
    _sortBtn.contentEdgeInsets = UIEdgeInsetsMake(2, 3, 2, 3);
    _sortBtn.primaryStyle = NO;
    [_sortBtn addTarget:self action:@selector(cycleSortMode) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_sortBtn];

    // Category tabs (6 compact tabs including "✓ МОИ" installed on iPhone)
    NSArray<NSString *> *titles = @[ @"ВСЕ", @"✓ МОИ", @"ПОРТЫ", @"ИГРЫ", @"СОЦ", @"УТИЛ" ];
    NSMutableArray<MBGlossButton *> *tabs = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles.count; i++) {
        MBGlossButton *b = [[MBGlossButton alloc] initWithTitle:titles[i]];
        b.tag = (NSInteger)i;
        b.titleLabel.font = [UIFont boldSystemFontOfSize:9.0];
        b.contentEdgeInsets = UIEdgeInsetsMake(2, 2, 2, 2);
        b.primaryStyle = (i == 0);
        [b addTarget:self action:@selector(tabTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:b];
        [tabs addObject:b];
    }
    _tabButtons = [tabs copy];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.backgroundColor = [UIColor clearColor];
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 84.0;
    _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:_tableView];

    _emptyLabel = [[UILabel alloc] init];
    _emptyLabel.font = [UIFont boldSystemFontOfSize:12.5];
    _emptyLabel.textColor = MBTextSoft();
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.hidden = YES;
    [self.view addSubview:_emptyLabel];

    _footerStatusBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _footerStatusBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.90];
    _footerStatusBtn.titleLabel.font = MBMono(9.5);
    _footerStatusBtn.titleLabel.adjustsFontSizeToFitWidth = YES;
    _footerStatusBtn.titleLabel.minimumScaleFactor = 0.75;
    [_footerStatusBtn setTitleColor:MBGreenDeep() forState:UIControlStateNormal];
    _footerStatusBtn.layer.borderWidth = 0.8;
    _footerStatusBtn.layer.borderColor = MBMintBorder().CGColor;
    [_footerStatusBtn addTarget:self action:@selector(showStorageManager) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_footerStatusBtn];

    _topBtn = [[MBGlossButton alloc] initWithTitle:@"▲"];
    _topBtn.primaryStyle = YES;
    _topBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
    _topBtn.layer.cornerRadius = 18.0;
    _topBtn.alpha = 0.0;
    [_topBtn addTarget:self action:@selector(scrollToTopTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_topBtn];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    CGFloat top = 22.0;
    CGFloat bot = 0.0;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wpartial-availability"
    if ([self.view respondsToSelector:NSSelectorFromString(@"safeAreaInsets")]) {
        top = MAX(22.0, self.view.safeAreaInsets.top + 2.0);
        bot = self.view.safeAreaInsets.bottom;
    }
#pragma clang diagnostic pop

    _headerView.frame = CGRectMake(10, top, W - 20, 48);
    _headerGrad.frame = _headerView.bounds;
    CGFloat hw = _headerView.bounds.size.width;
    _refreshBtn.frame = CGRectMake(hw - 36, 8, 30, 32);
    _addURLBtn.frame = CGRectMake(hw - 88, 8, 48, 32);
    _logoLabel.frame = CGRectMake(12, 5, hw - 104, 22);
    _subHeaderLabel.frame = CGRectMake(12, 27, hw - 104, 14);

    CGFloat y = CGRectGetMaxY(_headerView.frame) + 6;
    _appSyncBanner.frame = CGRectMake(10, y, W - 20, 32);

    y = CGRectGetMaxY(_appSyncBanner.frame) + 6;
    CGFloat filtW = 66.0;
    CGFloat sortW = 48.0;
    _searchField.frame = CGRectMake(10, y, W - 30 - filtW - sortW, 32);
    _sortBtn.frame = CGRectMake(W - 15 - filtW - sortW, y, sortW, 32);
    _iosFilterBtn.frame = CGRectMake(W - 10 - filtW, y, filtW, 32);

    y = CGRectGetMaxY(_searchField.frame) + 6;
    CGFloat gap = 3.5;
    CGFloat tabW = floor((W - 20.0 - gap * (_tabButtons.count - 1)) / (CGFloat)_tabButtons.count);
    for (NSUInteger i = 0; i < _tabButtons.count; i++) {
        _tabButtons[i].frame = CGRectMake(10 + i * (tabW + gap), y, tabW, 29);
    }

    y += 35.0;
    CGFloat footerH = 24.0;
    _footerStatusBtn.frame = CGRectMake(0, H - bot - footerH, W, footerH);
    _tableView.frame = CGRectMake(0, y, W, H - bot - footerH - y);
    _emptyLabel.frame = CGRectMake(24, y + 60, W - 48, 90);
    _topBtn.frame = CGRectMake(W - 48, H - bot - footerH - 46, 36, 36);
}

- (void)refreshStorageFooterWithNote:(nullable NSString *)note {
    uint64_t freeB = [MintBoxCatalog deviceFreeDiskBytes];
    _cachedFreeMB = (double)freeB / (1024.0 * 1024.0);
    NSString *freeStr = [MintBoxCatalog formatBytes:freeB];
    UIColor *txtCol = (_cachedFreeMB < 350.0) ? MBDanger() : ((_cachedFreeMB < 1024.0) ? MBAmberText() : MBGreenDeep());
    [_footerStatusBtn setTitleColor:txtCol forState:UIControlStateNormal];
    NSString *title = note.length
        ? [NSString stringWithFormat:@"%@  ·  💾 %@", note, freeStr]
        : [NSString stringWithFormat:@"Приложений: %lu/%lu  ·  💾 Свободно: %@ [⚙]",
           (unsigned long)_filteredEntries.count,
           (unsigned long)_allEntries.count,
           freeStr];
    [_footerStatusBtn setTitle:title forState:UIControlStateNormal];
}

- (void)showStorageManager {
    uint64_t freeB  = [MintBoxCatalog deviceFreeDiskBytes];
    uint64_t totalB = [MintBoxCatalog deviceTotalDiskBytes];
    uint64_t cacheB = [MintBoxCatalog mintBoxCacheBytes];
    NSString *msg = [NSString stringWithFormat:@"Свободно на iPhone: %@ из %@\nЗанято кэшем MintBox (иконки, скриншоты, temp .ipa): %@\n\nИгры, которые не влезут в свободную память, подсвечиваются предупреждением «⚠ мало места».",
                     [MintBoxCatalog formatBytes:freeB],
                     [MintBoxCatalog formatBytes:totalB],
                     [MintBoxCatalog formatBytes:cacheB]];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"💾 Память iPhone" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"🧹 Очистить кэш MintBox" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [MintBoxCatalog clearMintBoxCache];
        [self refreshStorageFooterWithNote:@"Кэш очищен"];
        [self->_tableView reloadData];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)scrollToTopTapped {
    if (_filteredEntries.count > 0) {
        [_tableView setContentOffset:CGPointZero animated:YES];
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    BOOL show = (scrollView.contentOffset.y > 600.0);
    CGFloat targetAlpha = show ? 0.94 : 0.0;
    if (fabs(_topBtn.alpha - targetAlpha) > 0.1) {
        [UIView animateWithDuration:0.18 animations:^{ self->_topBtn.alpha = targetAlpha; }];
    }
}

- (void)toggleIOSFilter {
    _onlyCompatibleIOS = !_onlyCompatibleIOS;
    NSString *iosShort = [[UIDevice currentDevice] systemVersion] ?: @"10.3";
    if (iosShort.length > 4) iosShort = [iosShort substringToIndex:4];
    [_iosFilterBtn setTitle:(_onlyCompatibleIOS ? [NSString stringWithFormat:@"✓ iOS %@", iosShort] : @"ВСЕ iOS") forState:UIControlStateNormal];
    _iosFilterBtn.primaryStyle = _onlyCompatibleIOS;
    [self applyFilter];
}

- (void)refreshAppSyncBanner {
    BOOL ok = [MintBoxCatalog isAppSyncUnifiedInstalled];
    if (ok) {
        _appSyncBanner.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.88];
        [_appSyncBanner setTitle:@"● AppSync Unified: Установлен · Direct JB готов [?]" forState:UIControlStateNormal];
        [_appSyncBanner setTitleColor:MBGreenDeep() forState:UIControlStateNormal];
        _appSyncBanner.layer.borderColor = MBMintBorder().CGColor;
    } else {
        _appSyncBanner.backgroundColor = MBAmberBg();
        [_appSyncBanner setTitle:@"▲ AppSync Unified не найден · активен Direct JB [?]" forState:UIControlStateNormal];
        [_appSyncBanner setTitleColor:MBAmberText() forState:UIControlStateNormal];
        _appSyncBanner.layer.borderColor = [UIColor colorWithRed:0.92 green:0.74 blue:0.30 alpha:1.0].CGColor;
    }
}

- (void)showAppSyncInfo {
    BOOL ok = [MintBoxCatalog isAppSyncUnifiedInstalled];
    NSString *msg = ok
        ? @"Твик AppSync Unified найден!\n\nMintBox 1.2 устанавливает .ipa через AppSync Unified, а если installd всё равно выдаст ошибку подписи (0xe800801c) — автоматически перезапустит installd или установит приложение напрямую в /Applications + uicache."
        : @"Для стандартной установки .ipa рекомендуется твик AppSync Unified (https://cydia.akemi.ai/).\n\nЕсли AppSync Unified не установлен или не активен в installd, MintBox '95 v1.2 автоматически использует встроенный Direct JB установщик (/Applications + uicache), а удалить приложение можно кнопкой «Удалить» внутри карточки приложения.";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"AppSync Unified"
                                                              message:msg
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Скопировать cydia.akemi.ai" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [UIPasteboard generalPasteboard].string = @"https://cydia.akemi.ai/";
        [self refreshStorageFooterWithNote:@"Скопировано: cydia.akemi.ai"];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)cycleSortMode {
    _sortMode = (_sortMode + 1) % 3;
    NSArray<NSString *> *lbls = @[ @"★Топ", @"А-Я", @"МБ↑" ];
    [_sortBtn setTitle:lbls[(NSUInteger)_sortMode] forState:UIControlStateNormal];
    _sortBtn.primaryStyle = (_sortMode != 0);
    [self applyFilter];
}

- (void)applyFilter {
    NSString *cat = _tabKeys[(NSUInteger)_selectedTab];
    NSString *q = [[_searchField.text ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    NSArray<MintBoxEntry *> *snapshot = _allEntries;
    NSDictionary<NSString *, NSString *> *instSnap = _installedVersions ?: @{};
    BOOL onlyCompat = _onlyCompatibleIOS;
    NSInteger sortMode = _sortMode;
    NSInteger gen = ++_filterGen;

    __weak typeof(self) weakSelf = self;
    dispatch_async(_filterQueue, ^{
        NSMutableArray<MintBoxEntry *> *compatList = [NSMutableArray arrayWithCapacity:([cat isEqualToString:@"installed"] ? 32 : snapshot.count)];
        NSMutableArray<MintBoxEntry *> *otherList = [NSMutableArray array];
        NSMutableSet<NSString *> *seenInstalledBids = [cat isEqualToString:@"installed"] ? [NSMutableSet set] : nil;

        for (MintBoxEntry *e in snapshot) {
            if ([cat isEqualToString:@"installed"]) {
                if (!e.bundleId.length || instSnap[e.bundleId] == nil) continue;
                if ([seenInstalledBids containsObject:e.bundleId]) continue;
                [seenInstalledBids addObject:e.bundleId];
            } else if (![cat isEqualToString:@"all"]) {
                if ([cat isEqualToString:@"ports"]) {
                    if (!e.isModernPort && ![e.category isEqualToString:@"ports"]) continue;
                } else if (![e.category isEqualToString:cat]) {
                    continue;
                }
            }
            if (q.length > 0) {
                if ([e.searchBlob rangeOfString:q].location == NSNotFound) continue;
            }
            if ([cat isEqualToString:@"installed"]) {
                // Float installed ports that have newer updates straight to the top of "✓ МОИ"
                NSString *iv = instSnap[e.bundleId];
                if (e.isModernPort && [MintBoxCatalog isVersion:e.version newerThan:iv]) {
                    [compatList insertObject:e atIndex:0];
                } else {
                    [compatList addObject:e];
                }
            } else if (e.compatibleCached) {
                [compatList addObject:e];
            } else if (!onlyCompat) {
                [otherList addObject:e];
            }
        }
        [compatList addObjectsFromArray:otherList];
        if (sortMode == 1) {
            [compatList sortUsingComparator:^NSComparisonResult(MintBoxEntry *a, MintBoxEntry *b) {
                return [a.name localizedCaseInsensitiveCompare:b.name];
            }];
        } else if (sortMode == 2) {
            [compatList sortUsingComparator:^NSComparisonResult(MintBoxEntry *a, MintBoxEntry *b) {
                if (a.sizeMB < b.sizeMB) return NSOrderedAscending;
                if (a.sizeMB > b.sizeMB) return NSOrderedDescending;
                return NSOrderedSame;
            }];
        }
        NSArray<MintBoxEntry *> *result = [compatList copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            MintBoxStoreViewController *s = weakSelf;
            if (!s || gen != s->_filterGen) return;
            s->_filteredEntries = result;
            [s->_tableView reloadData];
            if (result.count == 0) {
                s->_emptyLabel.hidden = NO;
                s->_emptyLabel.text = [cat isEqualToString:@"installed"]
                    ? @"На этом iPhone пока нет установленных приложений из каталога MintBox.\n\nПерейдите во вкладку «ВСЕ» или «ПОРТЫ» и установите любое приложение в 1 клик!"
                    : @"Ничего не найдено по вашему запросу.";
            } else {
                s->_emptyLabel.hidden = YES;
            }
            [s refreshStorageFooterWithNote:nil];
        });
    });
}

- (void)tabTapped:(MBGlossButton *)sender {
    _selectedTab = sender.tag;
    for (MBGlossButton *b in _tabButtons) b.primaryStyle = (b.tag == _selectedTab);
    if (_selectedTab == 1) {
        [self refreshInstalledMapAndFilter:YES];
    } else {
        [self applyFilter];
    }
}

- (void)searchChanged {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(applyFilter) object:nil];
    [self performSelector:@selector(applyFilter) withObject:nil afterDelay:0.10];
}
- (BOOL)textFieldShouldReturn:(UITextField *)textField { [textField resignFirstResponder]; return YES; }
- (void)refreshTapped { [self syncRemoteCatalogSilent:NO]; }

- (void)syncRemoteCatalogSilent:(BOOL)silent {
    if (!silent) [self refreshStorageFooterWithNote:@"Обновление каталога..."];
    __weak typeof(self) weakSelf = self;
    [MintBoxCatalog fetchRemoteCatalogWithCompletion:^(NSArray<MintBoxEntry *> *entries, NSString *errorMsg) {
        MintBoxStoreViewController *s = weakSelf;
        if (!s) return;
        if (entries.count > 0) {
            s->_allEntries = entries;
            [s applyFilter];
            if (!silent) [s refreshStorageFooterWithNote:[NSString stringWithFormat:@"Обновлено: %lu", (unsigned long)entries.count]];
        } else if (!silent) {
            [s refreshStorageFooterWithNote:[NSString stringWithFormat:@"Локальный (%@)", errorMsg ?: @"офлайн"]];
        }
    }];
}

- (void)openCustomURLPrompt {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"+ Установить свой .IPA"
                                                              message:@"Вставьте прямую ссылку на .ipa файл (любой порт, игру или приложение). Требуется AppSync Unified."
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
            @"subtitle": @"Свой .ipa по прямой ссылке",
            @"summary": [NSString stringWithFormat:@"Прямая установка .ipa по ссылке:\n%@\n\nТребуется твик AppSync Unified.", url],
            @"category": @"ports",
            @"categoryBadge": @"CUSTOM",
            @"version": @"IPA",
            @"minIOS": @"10.0",
            @"arch": @"arm64/armv7",
            @"size": @"URL",
            @"developer": @"Custom Link",
            @"ipaURL": url,
            @"isModernPort": @YES,
            @"portNote": @"Пользовательский .ipa"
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
        if (s) {
            [s refreshStorageFooterWithNote:nil];
            [s refreshInstalledMapAndFilter:(s->_selectedTab == 1)];
        }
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

    NSString *instVer = e.bundleId.length ? _installedVersions[e.bundleId] : nil;
    BOOL inst = (instVer != nil);
    BOOL hasUpd = inst && e.isModernPort && [MintBoxCatalog isVersion:e.version newerThan:instVer];
    BOOL compat = [e isCompatibleWithCurrentIOS];
    if (hasUpd) {
        cell.badgeLabel.text = @"↑ ОБНОВ.";
        cell.badgeLabel.backgroundColor = [UIColor colorWithRed:0.10 green:0.56 blue:0.86 alpha:1.0];
        cell.arrowLabel.text = @"ОБНОВИТЬ";
        cell.arrowLabel.backgroundColor = [UIColor colorWithRed:0.10 green:0.56 blue:0.86 alpha:1.0];
        cell.arrowLabel.textColor = [UIColor whiteColor];
    } else if (inst) {
        cell.badgeLabel.text = @"✓ ЕСТЬ";
        cell.badgeLabel.backgroundColor = [UIColor colorWithRed:0.10 green:0.52 blue:0.78 alpha:1.0];
        cell.arrowLabel.text = @"ОТКРЫТЬ";
        cell.arrowLabel.backgroundColor = MBGreenMain();
        cell.arrowLabel.textColor = [UIColor whiteColor];
    } else if (!compat) {
        cell.badgeLabel.text = [NSString stringWithFormat:@"iOS %@+", e.minIOS];
        cell.badgeLabel.backgroundColor = [UIColor colorWithRed:0.86 green:0.58 blue:0.12 alpha:1.0];
        cell.arrowLabel.text = @"СКАЧАТЬ";
        cell.arrowLabel.backgroundColor = MBMintSoftBg();
        cell.arrowLabel.textColor = MBGreenDeep();
    } else {
        NSString *ruCat = e.isModernPort ? @"ПОРТ"
            : ([e.category isEqualToString:@"games"] ? @"ИГРА"
               : ([e.category isEqualToString:@"social"] ? @"ВЕБ/СОЦ" : @"УТИЛИТА"));
        cell.badgeLabel.text = ruCat;
        cell.badgeLabel.backgroundColor = [MintBoxArt colorFromHex:e.accentHex fallback:MBGreenMain()];
        cell.arrowLabel.text = @"СКАЧАТЬ";
        cell.arrowLabel.backgroundColor = MBMintSoftBg();
        cell.arrowLabel.textColor = MBGreenDeep();
    }

    BOOL lowSpace = (!inst && e.sizeMB > 0.0 && _cachedFreeMB > 0.0 && [MintBoxCatalog estimatedInstallMBForEntry:e] > _cachedFreeMB);
    if (hasUpd) {
        cell.metaLabel.textColor = [UIColor colorWithRed:0.07 green:0.44 blue:0.74 alpha:1.0];
        cell.metaLabel.text = [NSString stringWithFormat:@"стоит v%@ → новая v%@ · %@", instVer, e.version, e.sizeText];
    } else if (lowSpace) {
        cell.metaLabel.textColor = MBDanger();
        cell.metaLabel.text = [NSString stringWithFormat:@"v%@ · %@ · ⚠ мало места", e.version, e.sizeText];
    } else {
        cell.metaLabel.textColor = MBGreenDeep();
        cell.metaLabel.text = [NSString stringWithFormat:@"v%@ · iOS %@%@ · %@",
                               e.version, e.minIOS, compat ? @" ✓" : @"+", e.sizeText];
    }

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
    self.window.backgroundColor = MBMilkBg();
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
