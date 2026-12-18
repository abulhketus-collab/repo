#import "GlintWindow.h"
#import "GlintPrefs.h"
#import "GlintStateManager.h"
#import "GlintPowerObserver.h"
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>
#import "CocxaceSoftSound.h"
#import <math.h>
#import <os/log.h>
#import "CocxaceLog.h"

// v1.3.0 Dynamic Island window for iOS 10.3.3 - 12.5.8:
// - Hosted in a dedicated passthrough UIViewController so UIKit on iOS 10-12
//   always renders and delivers touches cleanly without disturbing status bar.
// - Full-screen transparent overlay; only the capsule captures touches.
// - Persistent idle pill mode (glintAlwaysShowPill, default YES) keeps the
//   Dynamic Island visible at top-center even when idle, and tapping it opens
//   a live Quick Status card (clock + battery %).

#define kGlintCollapsedWidth      126.f
#define kGlintCollapsedHeight      32.f
#define kGlintExpandedMaxWidth    360.f
#define kGlintExpandedMaxRadius    38.f
#define kGlintScreenEdgeInset      16.f
#define kGlintTopGap                4.f

#define kGlintWaveCount 5
#define kGlintWaveWidth  3.f
#define kGlintWaveGap    3.f

#define GlintWinLog(fmt, ...) \
    do { if ([GlintPrefs debugEnabled]) \
        NSLog(@"[GlintWin] %@: " fmt, @(__PRETTY_FUNCTION__), ##__VA_ARGS__); } while(0)

@interface GlintHostViewController : UIViewController
@end

@implementation GlintHostViewController
- (BOOL)prefersStatusBarHidden { return NO; }
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.view.opaque = NO;
}
@end

@interface GlintWindow ()
{
    CGSize _screenSize;
    CGFloat _topInset;
    CGFloat _waveBaseHeights[kGlintWaveCount];
    BOOL _isShown;
    BOOL _isExpanded;
    BOOL _isIdleMode;
    BOOL _waveActive;
}

@property (nonatomic, strong) GlintHostViewController *hostVC;
@property (nonatomic, strong) UIView *islandView;
@property (nonatomic, strong) UIVisualEffectView *backdropView;
@property (nonatomic, strong) CAShapeLayer *glowRing;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *compactLabel;
@property (nonatomic, strong) NSArray<CALayer *> *waveLayers;
@property (nonatomic, strong) UIView *minimalDotView;
@property (nonatomic, strong) UIView *idleLensDot;

@property (nonatomic, assign) GlintStateType currentType;
@property (nonatomic, copy, nullable) NSString *currentKey;
@property (nonatomic, copy, nullable) NSString *currentTitle;
@property (nonatomic, copy, nullable) NSString *currentSubtitle;
@property (nonatomic, strong, nullable) NSTimer *autoCollapseTimer;

@end

@implementation GlintWindow

static GlintWindow *_sharedWindow = nil;

+ (instancetype)sharedWindow {
    if (!_sharedWindow) {
        _sharedWindow = [[self alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    }
    return _sharedWindow;
}

- (BOOL)_canAffectStatusBarAppearance { return NO; }
- (BOOL)_shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)o { return NO; }
- (BOOL)_ignoresHitTest { return NO; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        [self commonInit];
    }
    return self;
}

- (void)commonInit {
    _screenSize = [[UIScreen mainScreen] bounds].size;
    if (_screenSize.width <= 0.f || _screenSize.height <= 0.f) {
        _screenSize = CGSizeMake(320.f, 568.f);
    }
    _topInset = 20.f;

    self.screen = [UIScreen mainScreen];
    self.frame = CGRectMake(0, 0, _screenSize.width, _screenSize.height);
    self.windowLevel = UIWindowLevelAlert + 1.f;
    self.backgroundColor = [UIColor clearColor];
    self.opaque = NO;
    self.userInteractionEnabled = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.hidden = YES;

    _hostVC = [[GlintHostViewController alloc] init];
    _hostVC.view.frame = self.bounds;
    _hostVC.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.rootViewController = _hostVC;

    [self buildIsland];
    [self updatePosition];
    [self applyGlowPrefs];

    __weak typeof(self) weakSelf = self;
    [GlintPrefs installDarwinReloadObserver:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            GlintWindow *strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf updatePosition];
            [strongSelf applyGlowPrefs];
            GlintState *top = [[GlintStateManager sharedManager] topState];
            [strongSelf showState:top animated:YES];
        });
    }];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleSystemLayoutChange:)
                                                 name:UIApplicationDidChangeStatusBarOrientationNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Build

- (void)buildIsland {
    _islandView = [[UIView alloc] initWithFrame:CGRectZero];
    _islandView.backgroundColor = [UIColor colorWithWhite:0.04f alpha:0.95f];
    _islandView.clipsToBounds = YES;
    _islandView.userInteractionEnabled = YES;
    _islandView.layer.cornerRadius = kGlintCollapsedHeight / 2.f;
    _islandView.layer.shadowColor = [UIColor blackColor].CGColor;
    _islandView.layer.shadowOpacity = 0.50f;
    _islandView.layer.shadowRadius = 8.f;
    _islandView.layer.shadowOffset = CGSizeMake(0, 4);
    [_hostVC.view addSubview:_islandView];

    _backdropView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
    _backdropView.userInteractionEnabled = NO;
    _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_islandView addSubview:_backdropView];

    _glowRing = [CAShapeLayer layer];
    _glowRing.fillColor = [UIColor clearColor].CGColor;
    _glowRing.lineWidth = 2.f;
    _glowRing.hidden = YES;
    [_islandView.layer addSublayer:_glowRing];

    NSMutableArray<CALayer *> *waves = [NSMutableArray arrayWithCapacity:kGlintWaveCount];
    for (NSInteger i = 0; i < kGlintWaveCount; i++) {
        CALayer *wave = [CALayer layer];
        CGFloat bh = 5.f + (CGFloat)(i % 3) * 4.f;
        _waveBaseHeights[i] = bh;
        wave.bounds = CGRectMake(0, 0, kGlintWaveWidth, bh);
        wave.position = CGPointMake(0, 0);
        wave.backgroundColor = [UIColor colorWithWhite:1.f alpha:0.92f].CGColor;
        wave.cornerRadius = kGlintWaveWidth / 2.f;
        wave.hidden = YES;
        [_islandView.layer addSublayer:wave];
        [waves addObject:wave];
    }
    _waveLayers = [waves copy];

    _iconView = [[UIImageView alloc] init];
    _iconView.contentMode = UIViewContentModeScaleAspectFill;
    _iconView.layer.masksToBounds = YES;
    _iconView.layer.cornerRadius = 12.f;
    _iconView.hidden = YES;
    [_islandView addSubview:_iconView];

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.font = [UIFont boldSystemFontOfSize:17.f];
    _titleLabel.textColor = [UIColor whiteColor];
    _titleLabel.backgroundColor = [UIColor clearColor];
    _titleLabel.numberOfLines = 1;
    _titleLabel.minimumScaleFactor = 0.72f;
    _titleLabel.adjustsFontSizeToFitWidth = YES;
    _titleLabel.hidden = YES;
    [_islandView addSubview:_titleLabel];

    _subtitleLabel = [[UILabel alloc] init];
    _subtitleLabel.font = [UIFont systemFontOfSize:14.f];
    _subtitleLabel.textColor = [UIColor colorWithWhite:0.88f alpha:1.f];
    _subtitleLabel.backgroundColor = [UIColor clearColor];
    _subtitleLabel.numberOfLines = 1;
    _subtitleLabel.minimumScaleFactor = 0.7f;
    _subtitleLabel.adjustsFontSizeToFitWidth = YES;
    _subtitleLabel.hidden = YES;
    [_islandView addSubview:_subtitleLabel];

    _compactLabel = [[UILabel alloc] init];
    _compactLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.f weight:UIFontWeightSemibold];
    _compactLabel.textColor = [UIColor whiteColor];
    _compactLabel.textAlignment = NSTextAlignmentRight;
    _compactLabel.backgroundColor = [UIColor clearColor];
    _compactLabel.adjustsFontSizeToFitWidth = YES;
    _compactLabel.minimumScaleFactor = 0.7f;
    _compactLabel.hidden = YES;
    [_islandView addSubview:_compactLabel];

    _minimalDotView = [[UIView alloc] initWithFrame:CGRectZero];
    _minimalDotView.layer.cornerRadius = 5.f;
    _minimalDotView.layer.masksToBounds = YES;
    _minimalDotView.backgroundColor = [UIColor colorWithRed:0.f green:0.48f blue:1.f alpha:1.f];
    _minimalDotView.userInteractionEnabled = NO;
    _minimalDotView.hidden = YES;
    [_islandView addSubview:_minimalDotView];

    // Subtle dark-glass camera cutout dot for the idle Dynamic Island capsule.
    _idleLensDot = [[UIView alloc] initWithFrame:CGRectZero];
    _idleLensDot.backgroundColor = [UIColor colorWithRed:0.10f green:0.12f blue:0.18f alpha:0.95f];
    _idleLensDot.layer.borderWidth = 1.f;
    _idleLensDot.layer.borderColor = [UIColor colorWithWhite:1.f alpha:0.14f].CGColor;
    _idleLensDot.layer.cornerRadius = 5.f;
    _idleLensDot.userInteractionEnabled = NO;
    _idleLensDot.hidden = YES;
    [_islandView addSubview:_idleLensDot];

    [self addGestures];
}

- (void)addGestures {
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
    tap.numberOfTapsRequired = 1;
    [_islandView addGestureRecognizer:tap];

    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleDoubleTap:)];
    doubleTap.numberOfTapsRequired = 2;
    [tap requireGestureRecognizerToFail:doubleTap];
    [_islandView addGestureRecognizer:doubleTap];

    UISwipeGestureRecognizer *swipeUp = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipeUp:)];
    swipeUp.direction = UISwipeGestureRecognizerDirectionUp;
    [_islandView addGestureRecognizer:swipeUp];

    UISwipeGestureRecognizer *swipeDown = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipeDown:)];
    swipeDown.direction = UISwipeGestureRecognizerDirectionDown;
    [_islandView addGestureRecognizer:swipeDown];
}

#pragma mark - Geometry

- (CGSize)collapsedSize {
    return CGSizeMake(kGlintCollapsedWidth, kGlintCollapsedHeight);
}

- (CGSize)expandedSize {
    CGSize screen = _screenSize;
    if (screen.width <= 0.f) screen = [[UIScreen mainScreen] bounds].size;
    if (screen.width <= 0.f) screen = CGSizeMake(320.f, 568.f);

    CGFloat w = MIN(kGlintExpandedMaxWidth, screen.width - kGlintScreenEdgeInset);
    if (w < 180.f) w = MAX(120.f, screen.width - 8.f);

    CGFloat h = [GlintPrefs floatForKey:@"glintExpandedHeight" defaultValue:140.f];
    if (h < 100.f) h = 100.f;
    if (h > screen.height * 0.42f) h = screen.height * 0.42f;
    return CGSizeMake(w, h);
}

- (CGFloat)cornerRadiusForExpanded:(BOOL)expanded size:(CGSize)size {
    if (!expanded) return size.height / 2.f;
    CGFloat prefR = [GlintPrefs floatForKey:@"glintCornerRadius" defaultValue:24.f];
    CGFloat r = MAX(12.f, prefR);
    return MIN(kGlintExpandedMaxRadius, MIN(r, size.height * 0.45f));
}

- (CGRect)rectForSize:(CGSize)size {
    CGSize screen = _screenSize;
    if (screen.width <= 0.f) screen = [[UIScreen mainScreen] bounds].size;
    CGFloat x = roundf((screen.width - size.width) / 2.f);
    CGFloat y = _topInset + kGlintTopGap;
    return CGRectMake(x, y, size.width, size.height);
}

- (void)updatePosition {
    CGRect bounds = [[UIScreen mainScreen] bounds];
    if (bounds.size.width <= 0.f || bounds.size.height <= 0.f) bounds = CGRectMake(0, 0, 320.f, 568.f);
    _screenSize = bounds.size;

    CGFloat top = 20.f;
    @try {
        CGRect sb = [[UIApplication sharedApplication] statusBarFrame];
        CGFloat h = sb.size.height;
        if (h > 0.f && h <= 64.f) top = h;
    } @catch (NSException *e) { }
    _topInset = top;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGRect full = CGRectMake(0, 0, _screenSize.width, _screenSize.height);
    if (!CGRectEqualToRect(self.frame, full)) {
        self.frame = full;
        _hostVC.view.frame = full;
    }
    if (_islandView && _isShown) {
        CGSize size = _isExpanded ? [self expandedSize] : [self collapsedSize];
        CGRect f = [self rectForSize:size];
        _islandView.frame = f;
        CGFloat radius = [self cornerRadiusForExpanded:_isExpanded size:size];
        _islandView.layer.cornerRadius = radius;
        _islandView.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height) cornerRadius:radius].CGPath;
    }
    [CATransaction commit];
}

- (void)handleSystemLayoutChange:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updatePosition];
        if (_isShown) {
            [self applyLayoutForSize:(_isExpanded ? [self expandedSize] : [self collapsedSize]) expanded:_isExpanded];
        }
    });
}

- (BOOL)isVisible {
    return _isShown && !self.hidden;
}

#pragma mark - Hit testing (only the capsule is interactive)

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden || self.alpha < 0.01f || !_islandView || _islandView.hidden) return nil;
    CGPoint ptInIsland = [self convertPoint:point toView:_islandView];
    if (!CGRectContainsPoint(_islandView.bounds, ptInIsland)) return nil;
    UIView *hit = [_islandView hitTest:ptInIsland withEvent:event];
    return hit ?: _islandView;
}

#pragma mark - Show / hide / idle / expand / collapse

- (void)populateIdleQuickCard {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"HH:mm";
    NSString *timeStr = [fmt stringFromDate:[NSDate date]] ?: @"Glint";

    CGFloat cap = [GlintPowerObserver currentCapacity];
    if (cap < 0.f) {
        UIDevice *dev = [UIDevice currentDevice];
        dev.batteryMonitoringEnabled = YES;
        if (dev.batteryLevel >= 0.f) cap = dev.batteryLevel * 100.f;
    }
    BOOL chg = [GlintPowerObserver isCharging];
    NSString *bat = (cap >= 0.f) ? [NSString stringWithFormat:@"%.0f%%%@", cap, chg ? @" · Charging" : @""] : @"Ready";

    _iconView.image = nil;
    _titleLabel.text = [NSString stringWithFormat:@"Glint · %@", timeStr];
    _subtitleLabel.text = [NSString stringWithFormat:@"Battery %@ · Tap to collapse", bat];
    _compactLabel.text = @"";
    _waveActive = NO;
    [self setWavesVisible:NO];
    [self setBeatPulseActive:NO];
}

- (void)showIdlePillAnimated:(BOOL)animated {
    [self autoCollapseTimerInvalidate];
    BOOL wasShown = _isShown;
    _isShown = YES;
    _isIdleMode = YES;
    _waveActive = NO;
    self.currentType = GlintStateNone;
    self.currentKey = nil;
    self.currentTitle = nil;
    self.currentSubtitle = nil;
    [self setWavesVisible:NO];
    [self setBeatPulseActive:NO];
    [self populateIdleQuickCard];

    [self updatePosition];
    self.hidden = NO;
    self.alpha = 1.f;
    _islandView.hidden = NO;
    _islandView.alpha = 1.f;
    [_islandView.layer removeAnimationForKey:@"opacity"];

    if (!wasShown) {
        _isExpanded = NO;
        CGSize compact = [self collapsedSize];
        CGFloat compactRadius = compact.height / 2.f;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _islandView.frame = [self rectForSize:compact];
        _islandView.layer.cornerRadius = compactRadius;
        _islandView.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, compact.width, compact.height) cornerRadius:compactRadius].CGPath;
        [CATransaction commit];
        [self applyLayoutForSize:compact expanded:NO];
    } else {
        [self setExpanded:NO animated:animated];
    }
}

- (void)showState:(nullable GlintState *)state animated:(BOOL)animated {
    @autoreleasepool {
        @try {
            if ([GlintPrefs boolForKey:@"safetyDisabled" defaultValue:NO] ||
                ![GlintPrefs boolForKey:@"enableGlint" defaultValue:YES]) {
                [self hideIslandAnimated:NO];
                return;
            }

            GlintState *st = state;
            if (!st || st.type == GlintStateNone) {
                if ([GlintPrefs boolForKey:@"glintAlwaysShowPill" defaultValue:YES]) {
                    [self showIdlePillAnimated:animated];
                } else {
                    [self hideIslandAnimated:animated];
                }
                return;
            }

            BOOL wasShown = _isShown;
            BOOL sameKeyType = wasShown && !_isIdleMode &&
                               st.type == self.currentType &&
                               st.key.length > 0 &&
                               self.currentKey.length > 0 &&
                               [st.key isEqualToString:self.currentKey];
            BOOL sameText = sameKeyType &&
                            [(st.title ?: @"") isEqualToString:(self.currentTitle ?: @"")] &&
                            [(st.subtitle ?: @"") isEqualToString:(self.currentSubtitle ?: @"")];

            if (sameKeyType && (sameText || st.type == GlintStateTimer || st.type == GlintStateCharging)) {
                if (wasShown) {
                    self.currentTitle = st.title;
                    self.currentSubtitle = st.subtitle;
                    [self populateWithState:st];
                    [self applyLayoutForSize:(_isExpanded ? [self expandedSize] : [self collapsedSize]) expanded:_isExpanded];
                    return;
                }
            }

            _isIdleMode = NO;
            self.currentType = st.type;
            self.currentKey = st.key;
            self.currentTitle = st.title;
            self.currentSubtitle = st.subtitle;

            [self updatePosition];
            self.hidden = NO;
            self.alpha = 1.f;

            if (!wasShown) {
                _isShown = YES;
                _isExpanded = NO;
                _islandView.hidden = NO;
                _islandView.alpha = 1.f;
                [_islandView.layer removeAnimationForKey:@"opacity"];
                CGSize compact = [self collapsedSize];
                CGFloat compactRadius = compact.height / 2.f;
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                _islandView.frame = [self rectForSize:compact];
                _islandView.layer.cornerRadius = compactRadius;
                _islandView.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, compact.width, compact.height) cornerRadius:compactRadius].CGPath;
                [CATransaction commit];
                [self applyLayoutForSize:compact expanded:NO];
            }

            [self populateWithState:st];
            [self setExpanded:YES animated:animated];
            [self scheduleAutoCollapse];
            GlintWinLog(@"show state %ld key=%@", (long)st.type, st.key);
        } @catch (NSException *e) {
            NSLog(@"[Glint] showState error: %@", e);
            CocxaceLog(@"Glint", @"error", @"exception", @"%@", e);
            self.hidden = YES;
            _isShown = NO;
        }
    }
}

- (void)setExpanded:(BOOL)expanded animated:(BOOL)animated {
    if (!_islandView) return;
    CGSize size = expanded ? [self expandedSize] : [self collapsedSize];
    CGRect targetFrame = [self rectForSize:size];
    CGFloat targetRadius = [self cornerRadiusForExpanded:expanded size:size];

    CGRect oldFrame = _islandView.frame;
    CGFloat oldRadius = _islandView.layer.cornerRadius;
    BOOL canAnimate = animated && _isShown && !self.hidden && !CGRectEqualToRect(oldFrame, targetFrame);

    _isExpanded = expanded;
    [self applyLayoutForSize:size expanded:expanded];

    UIBezierPath *newPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height) cornerRadius:targetRadius];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _islandView.layer.cornerRadius = targetRadius;
    _islandView.layer.shadowPath = newPath.CGPath;
    [CATransaction commit];

    if (!canAnimate) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _islandView.frame = targetFrame;
        [CATransaction commit];
        return;
    }

    CGFloat stiff = [GlintPrefs floatForKey:@"glintSpringStiffness" defaultValue:200.f];
    CGFloat dampRaw = [GlintPrefs floatForKey:@"glintSpringDamping" defaultValue:18.f];
    CGFloat damping = fmaxf(0.55f, fminf(0.95f, dampRaw / 24.f));
    CFTimeInterval duration = expanded ? fmax(0.28, fmin(0.60, 90.0 / fmax(100.0, stiff))) : 0.30;

    UIBezierPath *oldPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, oldFrame.size.width, oldFrame.size.height) cornerRadius:oldRadius];
    [self addBasicAnimation:@"cornerRadius" layer:_islandView.layer from:@(oldRadius) to:@(targetRadius) duration:duration];
    [self addBasicAnimation:@"shadowPath" layer:_islandView.layer from:(__bridge id)oldPath.CGPath to:(__bridge id)newPath.CGPath duration:duration];

    [UIView animateWithDuration:duration
                          delay:0
         usingSpringWithDamping:damping
          initialSpringVelocity:0.35
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
                         _islandView.frame = targetFrame;
                     }
                     completion:nil];
}

- (void)addBasicAnimation:(NSString *)keyPath layer:(CALayer *)layer from:(id)from to:(id)to duration:(CFTimeInterval)duration {
    if (!layer || !keyPath) return;
    CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:keyPath];
    anim.fromValue = from;
    anim.toValue = to;
    anim.duration = duration;
    anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [layer addAnimation:anim forKey:keyPath];
}

- (void)collapseAnimated:(BOOL)animated {
    if (!_isShown) return;
    [self setExpanded:NO animated:animated];
}

- (void)hideIslandAnimated:(BOOL)animated {
    [self autoCollapseTimerInvalidate];
    BOOL wasShown = _isShown;
    _isShown = NO;
    _isExpanded = NO;
    _isIdleMode = NO;
    _waveActive = NO;
    self.currentKey = nil;
    self.currentTitle = nil;
    self.currentSubtitle = nil;
    [self setWavesVisible:NO];
    [self setBeatPulseActive:NO];
    if (!wasShown || self.hidden) {
        self.hidden = YES;
        _islandView.alpha = 1.f;
        return;
    }
    if (animated) {
        [UIView animateWithDuration:0.22
                              delay:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
                             _islandView.alpha = 0.f;
                         }
                         completion:^(BOOL finished) {
                             if (!_isShown) {
                                 self.hidden = YES;
                                 _islandView.alpha = 1.f;
                             }
                         }];
    } else {
        self.hidden = YES;
        _islandView.alpha = 1.f;
    }
}

#pragma mark - Content

- (UIColor *)accentColorForType:(GlintStateType)type {
    switch (type) {
        case GlintStateTorch:    return [UIColor colorWithRed:1.0f green:0.84f blue:0.15f alpha:1.f];
        case GlintStateCharging: return [UIColor colorWithRed:0.20f green:0.86f blue:0.42f alpha:1.f];
        case GlintStateMusic:    return [UIColor colorWithRed:1.0f green:0.28f blue:0.40f alpha:1.f];
        case GlintStateTimer:    return [UIColor colorWithRed:1.0f green:0.62f blue:0.10f alpha:1.f];
        case GlintStateNotification: return [UIColor colorWithRed:0.25f green:0.55f blue:1.f alpha:1.f];
        default: return [UIColor colorWithRed:0.25f green:0.60f blue:1.f alpha:1.f];
    }
}

- (void)populateWithState:(nullable GlintState *)state {
    if (!state) {
        [self populateIdleQuickCard];
        return;
    }

    _iconView.image = state.icon;
    _titleLabel.text = state.title;
    _subtitleLabel.text = state.subtitle;

    // Compact pill trailing readout for live timer (MM:SS) or charging (%).
    if (state.type == GlintStateTimer) {
        NSString *t = [state.title stringByReplacingOccurrencesOfString:@"⏱ " withString:@""];
        _compactLabel.text = t ?: @"";
        _compactLabel.textColor = [UIColor colorWithRed:1.0f green:0.68f blue:0.18f alpha:1.f];
    } else if (state.type == GlintStateCharging) {
        _compactLabel.text = state.subtitle ?: @"";
        _compactLabel.textColor = [UIColor colorWithRed:0.25f green:0.90f blue:0.45f alpha:1.f];
    } else {
        _compactLabel.text = @"";
    }

    BOOL isMusic = (state.type == GlintStateMusic);
    BOOL playing = state.isPlaying;
    _waveActive = (isMusic && playing);
    BOOL beatPulse = [GlintPrefs boolForKey:@"glintBeatPulse" defaultValue:YES];
    [self setBeatPulseActive:(isMusic && playing && beatPulse)];

    _minimalDotView.backgroundColor = [self accentColorForType:state.type];
}

- (void)applyLayoutForSize:(CGSize)size expanded:(BOOL)expanded {
    if (!_islandView) return;
    CGFloat w = size.width;
    CGFloat h = size.height;
    CGFloat radius = [self cornerRadiusForExpanded:expanded size:size];
    BOOL minimal = [[GlintPrefs stringForKey:@"glintPosition" defaultValue:@"top"] isEqualToString:@"minimal"];
    BOOL hasIcon = (_iconView.image != nil);

    CGFloat ringInset = 1.5f;
    CGFloat ringW = MAX(0.f, w - ringInset * 2.f);
    CGFloat ringH = MAX(0.f, h - ringInset * 2.f);
    CGFloat ringRadius = MAX(0.f, radius - ringInset);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _glowRing.frame = CGRectMake(ringInset, ringInset, ringW, ringH);
    _glowRing.path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, ringW, ringH) cornerRadius:ringRadius].CGPath;
    [CATransaction commit];

    if (expanded) {
        _idleLensDot.hidden = YES;
        _compactLabel.hidden = YES;
        if (minimal && !_isIdleMode) {
            _iconView.hidden = YES;
            _titleLabel.hidden = YES;
            _subtitleLabel.hidden = YES;
            _minimalDotView.hidden = NO;
            _minimalDotView.frame = CGRectMake((w - 20.f) / 2.f, (h - 20.f) / 2.f, 20.f, 20.f);
            _minimalDotView.layer.cornerRadius = 10.f;
            [self setWavesVisible:NO];
        } else {
            CGFloat pad = 16.f;
            CGFloat iconSize = 46.f;
            CGFloat labelX = pad;
            if (hasIcon) {
                _iconView.hidden = NO;
                _iconView.frame = CGRectMake(pad, (h - iconSize) / 2.f, iconSize, iconSize);
                _iconView.layer.cornerRadius = 12.f;
                labelX = pad + iconSize + 12.f;
            } else {
                _iconView.hidden = YES;
            }

            _titleLabel.hidden = NO;
            _subtitleLabel.hidden = NO;
            _minimalDotView.hidden = YES;
            _titleLabel.font = [UIFont boldSystemFontOfSize:17.f];
            _subtitleLabel.font = [UIFont systemFontOfSize:14.f];

            CGFloat wavesReserve = _waveActive ? 46.f : 0.f;
            CGFloat labelW = MAX(60.f, w - labelX - pad - wavesReserve);
            _titleLabel.frame = CGRectMake(labelX, h / 2.f - 24.f, labelW, 22.f);
            _subtitleLabel.frame = CGRectMake(labelX, h / 2.f + 2.f, labelW, 19.f);

            if (_waveActive) {
                [self layoutWavesVisible:YES width:w height:h];
            } else {
                [self setWavesVisible:NO];
            }
        }
    } else {
        _titleLabel.hidden = YES;
        _subtitleLabel.hidden = YES;
        [self setWavesVisible:NO];

        if (_isIdleMode) {
            _iconView.hidden = YES;
            _compactLabel.hidden = YES;
            _minimalDotView.hidden = YES;
            _idleLensDot.hidden = NO;
            _idleLensDot.frame = CGRectMake(w - 24.f, (h - 10.f) / 2.f, 10.f, 10.f);
            _idleLensDot.layer.cornerRadius = 5.f;
        } else if (minimal) {
            _idleLensDot.hidden = YES;
            _iconView.hidden = YES;
            _compactLabel.hidden = YES;
            _minimalDotView.hidden = NO;
            _minimalDotView.frame = CGRectMake((w - 12.f) / 2.f, (h - 12.f) / 2.f, 12.f, 12.f);
            _minimalDotView.layer.cornerRadius = 6.f;
        } else {
            _idleLensDot.hidden = YES;
            BOOL hasCompactText = (_compactLabel.text.length > 0);
            if (hasIcon) {
                _iconView.hidden = NO;
                _iconView.frame = CGRectMake(7.f, (h - 20.f) / 2.f, 20.f, 20.f);
                _iconView.layer.cornerRadius = 6.f;
            } else {
                _iconView.hidden = YES;
            }
            if (hasCompactText) {
                _compactLabel.hidden = NO;
                _compactLabel.frame = CGRectMake(32.f, (h - 18.f) / 2.f, w - 42.f, 18.f);
                _minimalDotView.hidden = YES;
            } else {
                _compactLabel.hidden = YES;
                _minimalDotView.hidden = NO;
                CGFloat dotX = hasIcon ? (w - 18.f) : ((w - 10.f) / 2.f);
                CGFloat dotS = hasIcon ? 8.f : 10.f;
                _minimalDotView.frame = CGRectMake(dotX, (h - dotS) / 2.f, dotS, dotS);
                _minimalDotView.layer.cornerRadius = dotS / 2.f;
            }
        }
    }
}

- (void)layoutWavesVisible:(BOOL)visible width:(CGFloat)w height:(CGFloat)h {
    if (!visible) {
        [self setWavesVisible:NO];
        return;
    }
    CGFloat total = _waveLayers.count * kGlintWaveWidth + (_waveLayers.count - 1) * kGlintWaveGap;
    CGFloat startX = w - 16.f - total;
    CGFloat cy = h / 2.f;
    for (NSInteger i = 0; i < _waveLayers.count; i++) {
        CALayer *wave = _waveLayers[i];
        CGFloat baseH = _waveBaseHeights[i];
        wave.hidden = NO;
        wave.bounds = CGRectMake(0, 0, kGlintWaveWidth, baseH);
        wave.position = CGPointMake(startX + i * (kGlintWaveWidth + kGlintWaveGap) + kGlintWaveWidth / 2.f, cy);
        wave.cornerRadius = kGlintWaveWidth / 2.f;
        if (![wave animationForKey:@"waveScale"]) {
            CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"transform.scale.y"];
            anim.fromValue = @(0.45f);
            anim.toValue = @(1.55f);
            anim.duration = 0.32f + 0.07f * i;
            anim.autoreverses = YES;
            anim.repeatCount = HUGE_VALF;
            anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [wave addAnimation:anim forKey:@"waveScale"];
        }
    }
}

- (void)setWavesVisible:(BOOL)visible {
    for (CALayer *layer in _waveLayers) {
        if (visible) {
            layer.hidden = NO;
        } else {
            layer.hidden = YES;
            [layer removeAnimationForKey:@"waveScale"];
        }
    }
}

#pragma mark - Glow engine

- (void)applyGlowPrefs {
    if (!_islandView) return;
    CALayer *host = _islandView.layer;
    @try {
        BOOL enabled  = [GlintPrefs boolForKey:@"glintGlowEnabled" defaultValue:YES];
        CGFloat strength = [GlintPrefs floatForKey:@"glintGlowStrength" defaultValue:55.f] / 100.f;
        CGFloat glowRadius = [GlintPrefs floatForKey:@"glintGlowRadius" defaultValue:14.f];
        BOOL rainbow   = [GlintPrefs boolForKey:@"glintGlowRainbow" defaultValue:NO];
        BOOL blink     = [GlintPrefs boolForKey:@"glintGlowBlink" defaultValue:NO];
        CGFloat speed  = [GlintPrefs floatForKey:@"glintGlowSpeed" defaultValue:5.f];
        CGFloat hue1   = [GlintPrefs floatForKey:@"glintGlowHue"  defaultValue:190.f];
        CGFloat hue2   = [GlintPrefs floatForKey:@"glintGlowHue2" defaultValue:258.f];

        [host removeAnimationForKey:@"glintGlowRainbow"];
        [host removeAnimationForKey:@"glintGlowBlink"];
        [_glowRing removeAnimationForKey:@"glintGlowRainbow"];
        [_glowRing removeAnimationForKey:@"glintGlowBlink"];

        if (!enabled) {
            host.shadowColor = [UIColor blackColor].CGColor;
            host.shadowOpacity = 0.40f;
            host.shadowRadius = 7.f;
            host.shadowOffset = CGSizeMake(0, 4);
            _glowRing.hidden = YES;
            return;
        }

        UIColor *c1 = [UIColor colorWithHue:hue1 / 360.f saturation:0.85f brightness:1.f alpha:1.f];
        UIColor *c2 = [UIColor colorWithHue:hue2 / 360.f saturation:0.85f brightness:1.f alpha:1.f];

        CGFloat baseOpacity = 0.25f + 0.55f * strength;
        host.shadowColor = c1.CGColor;
        host.shadowOpacity = baseOpacity;
        host.shadowRadius = glowRadius;
        host.shadowOffset = CGSizeZero;

        _glowRing.strokeColor = c2.CGColor;
        _glowRing.lineWidth = 1.5f + 1.5f * strength;
        _glowRing.hidden = NO;

        if (rainbow) {
            NSMutableArray *stops = [NSMutableArray arrayWithCapacity:13];
            for (NSInteger i = 0; i <= 12; i++) {
                UIColor *c = [UIColor colorWithHue:(i % 12) / 12.f saturation:0.9f brightness:1.f alpha:1.f];
                [stops addObject:(__bridge id)c.CGColor];
            }
            CGFloat dur = MAX(2.0, 14.0 - speed);

            CAKeyframeAnimation *shadow = [CAKeyframeAnimation animationWithKeyPath:@"shadowColor"];
            shadow.values = stops;
            shadow.duration = dur;
            shadow.repeatCount = HUGE_VALF;
            shadow.calculationMode = kCAAnimationLinear;
            [host addAnimation:shadow forKey:@"glintGlowRainbow"];

            CAKeyframeAnimation *ring = [CAKeyframeAnimation animationWithKeyPath:@"strokeColor"];
            ring.values = stops;
            ring.duration = dur;
            ring.repeatCount = HUGE_VALF;
            ring.calculationMode = kCAAnimationLinear;
            [_glowRing addAnimation:ring forKey:@"glintGlowRainbow"];
        }

        if (blink) {
            CAKeyframeAnimation *shadowBlink = [CAKeyframeAnimation animationWithKeyPath:@"shadowOpacity"];
            shadowBlink.values = @[ @(baseOpacity), @(0.0f) ];
            shadowBlink.keyTimes = @[ @0.0f, @0.5f ];
            shadowBlink.duration = 2.0;
            shadowBlink.repeatCount = HUGE_VALF;
            shadowBlink.calculationMode = kCAAnimationDiscrete;
            [host addAnimation:shadowBlink forKey:@"glintGlowBlink"];

            CAKeyframeAnimation *ringBlink = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
            ringBlink.values = @[ @1.0f, @(0.0f) ];
            ringBlink.keyTimes = @[ @0.0f, @0.5f ];
            ringBlink.duration = 2.0;
            ringBlink.repeatCount = HUGE_VALF;
            ringBlink.calculationMode = kCAAnimationDiscrete;
            [_glowRing addAnimation:ringBlink forKey:@"glintGlowBlink"];
        }
    } @catch (NSException *e) {
        GlintWinLog(@"applyGlowPrefs exception: %@", e);
    }
}

#pragma mark - Beat pulse

- (void)setBeatPulseActive:(BOOL)active {
    NSArray<CALayer *> *targets = @[_iconView.layer, _minimalDotView.layer];
    for (CALayer *l in targets) {
        if (!l) continue;
        if (active) {
            if ([l animationForKey:@"glintBeat"]) continue;
            CAKeyframeAnimation *beat = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
            beat.values  = @[ @1.0f, @1.07f, @1.0f ];
            beat.keyTimes = @[ @0.0f, @0.5f, @1.0f ];
            beat.duration = 0.5f;
            beat.repeatCount = HUGE_VALF;
            beat.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [l addAnimation:beat forKey:@"glintBeat"];
        } else {
            [l removeAnimationForKey:@"glintBeat"];
        }
    }
}

#pragma mark - Auto collapse

- (void)scheduleAutoCollapse {
    [self autoCollapseTimerInvalidate];
    CGFloat delay = [GlintPrefs floatForKey:@"glintAutoCollapseDelay" defaultValue:4.f];
    if (delay <= 0.f) return;
    _autoCollapseTimer = [NSTimer scheduledTimerWithTimeInterval:delay
                                                          target:self
                                                        selector:@selector(autoCollapseFire)
                                                        userInfo:nil
                                                         repeats:NO];
}

- (void)autoCollapseTimerInvalidate {
    if (_autoCollapseTimer) {
        [_autoCollapseTimer invalidate];
        _autoCollapseTimer = nil;
    }
}

- (void)autoCollapseFire {
    _autoCollapseTimer = nil;
    [self collapseAnimated:YES];
}

#pragma mark - Teardown

- (void)destroy {
    GlintWinLog(@"destroy");
    [self autoCollapseTimerInvalidate];
    _isShown = NO;
    _isExpanded = NO;
    _isIdleMode = NO;
    _waveActive = NO;
    [self setWavesVisible:NO];
    [self setBeatPulseActive:NO];
    [_islandView.layer removeAllAnimations];
    [_glowRing removeAllAnimations];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    for (UIGestureRecognizer *g in _islandView.gestureRecognizers) [_islandView removeGestureRecognizer:g];

    [_islandView removeFromSuperview];
    _islandView = nil;
    _backdropView = nil;
    _glowRing = nil;
    _iconView = nil;
    _titleLabel = nil;
    _subtitleLabel = nil;
    _compactLabel = nil;
    _minimalDotView = nil;
    _idleLensDot = nil;
    _waveLayers = nil;
    _currentKey = nil;
    _currentTitle = nil;
    _currentSubtitle = nil;

    self.hidden = YES;
    self.rootViewController = nil;
    _hostVC = nil;
    _sharedWindow = nil;
    GlintWinLog(@"window destroyed");
}

#pragma mark - Gestures

- (void)handleTap:(UITapGestureRecognizer *)g {
    if (!_isShown) return;
    if ([GlintPrefs boolForKey:@"glintHapticOnTap" defaultValue:YES]) {
        CocxacePlaySoftGlintTap();
    }
    if (_isIdleMode) {
        if (!_isExpanded) {
            [self populateIdleQuickCard];
            [self setExpanded:YES animated:YES];
            [self scheduleAutoCollapse];
        } else {
            [self collapseAnimated:YES];
        }
        return;
    }
    GlintState *top = [[GlintStateManager sharedManager] topState];
    if (!top || top.type == GlintStateNone) {
        [self collapseAnimated:YES];
        return;
    }
    if (!_isExpanded) {
        [self setExpanded:YES animated:YES];
        [self scheduleAutoCollapse];
        return;
    }
    [self collapseAnimated:YES];
    if (top.bundleID && top.bundleID.length) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [[GlintStateManager sharedManager] openBundleID:top.bundleID];
        });
    }
}

- (void)handleDoubleTap:(UITapGestureRecognizer *)g {
    GlintState *top = [[GlintStateManager sharedManager] topState];
    if (top && top.bundleID && top.bundleID.length) {
        [[GlintStateManager sharedManager] openBundleID:top.bundleID];
    }
    [self collapseAnimated:YES];
}

- (void)handleSwipeUp:(UISwipeGestureRecognizer *)g {
    [self collapseAnimated:YES];
}

- (void)handleSwipeDown:(UISwipeGestureRecognizer *)g {
    if (!_isShown) return;
    if (_isIdleMode) [self populateIdleQuickCard];
    [self setExpanded:YES animated:YES];
    [self scheduleAutoCollapse];
}

@end
