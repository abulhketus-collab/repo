#import "CocxaceZoomDialView.h"
#import <math.h>

static UIColor *CZDYellow(void) {
    return [UIColor colorWithRed:1.0 green:0.84 blue:0.04 alpha:1.0];
}

@implementation CocxaceZoomDialView {
    NSInteger _showToken;
    BOOL _isShown;
    CGPoint _panStart;
    CGFloat _panStartProgress;
    NSTimer *_autoHideTimer;
}

@synthesize isShown = _isShown;

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.userInteractionEnabled = YES;
        self.contentMode = UIViewContentModeRedraw;
        self.clearsContextBeforeDrawing = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _factor = 1.0;
        _maxZoom = 5.0;
        _dialScaleMax = 15.0;
        _mmBase = 26.0;

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleDialPan:)];
        [self addGestureRecognizer:pan];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleDialTap:)];
        [self addGestureRecognizer:tap];
    }
    return self;
}

- (void)dealloc {
    [_autoHideTimer invalidate];
}

- (void)setFactor:(CGFloat)factor {
    if (factor < 1.0) factor = 1.0;
    if (factor > 15.0) factor = 15.0;
    if (fabs(factor - _factor) > 0.0005) {
        _factor = factor;
        [self setNeedsDisplay];
    }
}

- (void)setMaxZoom:(CGFloat)maxZoom {
    if (maxZoom < 1.0) maxZoom = 1.0;
    _maxZoom = maxZoom;
    [self setNeedsDisplay];
}

- (void)setDialScaleMax:(CGFloat)dialScaleMax {
    if (dialScaleMax <= 1.0) dialScaleMax = 15.0;
    _dialScaleMax = dialScaleMax;
    [self setNeedsDisplay];
}

- (void)setMmBase:(CGFloat)mmBase {
    _mmBase = (mmBase > 1.0) ? mmBase : 26.0;
    [self setNeedsDisplay];
}

#pragma mark - Mapping

+ (CGFloat)progressForFactor:(CGFloat)factor dialScaleMax:(CGFloat)dialScaleMax {
    CGFloat scaleMax = (dialScaleMax > 1.0) ? dialScaleMax : 15.0;
    CGFloat f = factor;
    if (f < 1.0) f = 1.0;
    if (f > scaleMax) f = scaleMax;
    return (CGFloat)(log((double)f) / log((double)scaleMax));
}

+ (CGFloat)factorForDialProgress:(CGFloat)progress dialScaleMax:(CGFloat)dialScaleMax maxZoom:(CGFloat)maxZoom {
    CGFloat scaleMax = (dialScaleMax > 1.0) ? dialScaleMax : 15.0;
    if (progress < 0.0) progress = 0.0;
    if (progress > 1.0) progress = 1.0;
    CGFloat f = (CGFloat)pow((double)scaleMax, (double)progress);
    CGFloat hi = (maxZoom > 1.0) ? maxZoom : 1.0;
    if (f > hi) f = hi;
    if (f < 1.0) f = 1.0;
    return f;
}

#pragma mark - Dial geometry helpers

- (CGPoint)dialCenter {
    CGFloat W = self.bounds.size.width;
    CGFloat H = self.bounds.size.height;
    CGFloat cy = H - 230.0;
    if (H < 480.0) cy = H * 0.58;
    return CGPointMake(W / 2.0, cy);
}

- (CGFloat)dialRadius {
    CGFloat W = self.bounds.size.width;
    return (W < 310.0) ? (W * 0.29) : 90.0;
}

#pragma mark - Direct watch-bezel interaction

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!_isShown || self.hidden || self.alpha < 0.05) return nil;
    // Allow shutter / top bar taps to pass through while catching touches inside the dial band.
    CGPoint c = [self dialCenter];
    CGFloat R = [self dialRadius];
    CGFloat dy = point.y - c.y;
    if (dy > 62.0) return nil; // Keep shutter button & mode tabs clickable while dial is open
    if (point.y < 60.0) return nil; // Keep top pills clickable
    CGFloat dist = hypot(point.x - c.x, point.y - c.y);
    if (dist <= R + 58.0) {
        return self;
    }
    return self;
}

- (void)handleDialPan:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan) {
        [self cancelAutoHide];
        _panStart = [pan locationInView:self];
        _panStartProgress = [CocxaceZoomDialView progressForFactor:self.factor dialScaleMax:self.dialScaleMax];
        if (self.onInteractionActivity) self.onInteractionActivity();
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        CGPoint p = [pan locationInView:self];
        CGFloat dx = p.x - _panStart.x;
        CGFloat dy = _panStart.y - p.y;
        CGFloat progress = _panStartProgress + (dx * 0.85 + dy * 0.45) / 220.0;
        if (progress < 0.0) progress = 0.0;
        if (progress > 1.0) progress = 1.0;
        CGFloat newFactor = [CocxaceZoomDialView factorForDialProgress:progress
                                                          dialScaleMax:self.dialScaleMax
                                                               maxZoom:self.maxZoom];
        self.factor = newFactor;
        if (self.onZoomFactorChanged) self.onZoomFactorChanged(newFactor);
    } else {
        [self scheduleAutoHideAfter:1.5];
    }
}

- (void)handleDialTap:(UITapGestureRecognizer *)tap {
    CGPoint p = [tap locationInView:self];
    CGPoint c = [self dialCenter];
    CGFloat R = [self dialRadius];
    CGFloat dist = hypot(p.x - c.x, p.y - c.y);
    // Tap on the arc jumps directly to that angle; tap outside dismisses dial.
    if (dist >= R - 34.0 && dist <= R + 34.0 && p.y <= c.y + 18.0) {
        CGFloat angle = atan2(p.y - c.y, p.x - c.x);
        if (angle < 0.0) angle += (CGFloat)(2.0 * M_PI);
        CGFloat startRad = (CGFloat)(200.0 * M_PI / 180.0);
        CGFloat endRad = (CGFloat)(340.0 * M_PI / 180.0);
        CGFloat u = (angle - startRad) / (endRad - startRad);
        if (u < 0.0) u = 0.0;
        if (u > 1.0) u = 1.0;
        CGFloat newFactor = [CocxaceZoomDialView factorForDialProgress:u
                                                          dialScaleMax:self.dialScaleMax
                                                               maxZoom:self.maxZoom];
        self.factor = newFactor;
        if (self.onZoomFactorChanged) self.onZoomFactorChanged(newFactor);
        [self scheduleAutoHideAfter:1.5];
    } else {
        if (self.onRequestDismiss) self.onRequestDismiss();
        else [self hideAnimated:YES];
    }
}

- (void)scheduleAutoHideAfter:(NSTimeInterval)delay {
    [self cancelAutoHide];
    if (delay <= 0.0) return;
    _autoHideTimer = [NSTimer scheduledTimerWithTimeInterval:delay
                                                      target:self
                                                    selector:@selector(autoHideFired)
                                                    userInfo:nil
                                                     repeats:NO];
}

- (void)cancelAutoHide {
    if (_autoHideTimer) {
        [_autoHideTimer invalidate];
        _autoHideTimer = nil;
    }
}

- (void)autoHideFired {
    _autoHideTimer = nil;
    if (self.onRequestDismiss) self.onRequestDismiss();
    else [self hideAnimated:YES];
}

#pragma mark - Presentation

- (void)showInView:(UIView *)host animated:(BOOL)animated {
    if (!host) return;
    [self cancelAutoHide];
    _showToken += 1;
    _isShown = YES;
    if (self.superview != host) {
        [self removeFromSuperview];
        self.frame = host.bounds;
        [host addSubview:self];
    } else {
        [host bringSubviewToFront:self];
    }
    self.hidden = NO;
    [self setNeedsDisplay];
    if (animated) {
        self.alpha = 0.0;
        self.transform = CGAffineTransformMakeScale(0.94, 0.94);
        [UIView animateWithDuration:0.16
                              delay:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut
                         animations:^{
                             self.alpha = 1.0;
                             self.transform = CGAffineTransformIdentity;
                         }
                         completion:nil];
    } else {
        self.alpha = 1.0;
        self.transform = CGAffineTransformIdentity;
    }
}

- (void)hideAnimated:(BOOL)animated {
    [self cancelAutoHide];
    _isShown = NO;
    if (self.superview == nil) return;
    _showToken += 1;
    NSInteger token = _showToken;
    if (!animated) {
        [self removeFromSuperview];
        self.alpha = 1.0;
        self.transform = CGAffineTransformIdentity;
        return;
    }
    [UIView animateWithDuration:0.14
                          delay:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseIn
                     animations:^{
                         self.alpha = 0.0;
                         self.transform = CGAffineTransformMakeScale(0.96, 0.96);
                     }
                     completion:^(BOOL finished) {
                         if (token != _showToken) return;
                         [self removeFromSuperview];
                         self.alpha = 1.0;
                         self.transform = CGAffineTransformIdentity;
                     }];
}

#pragma mark - Drawing helpers

- (NSString *)zoomTextForFactor:(CGFloat)factor {
    CGFloat rounded = round(factor);
    if (fabs(factor - rounded) < 0.06) {
        return [NSString stringWithFormat:@"%.0fx", (double)rounded];
    }
    if (factor >= 9.95) {
        return [NSString stringWithFormat:@"%.0fx", (double)factor];
    }
    return [NSString stringWithFormat:@"%.1fx", (double)factor];
}

- (void)drawText:(NSString *)text
         atPoint:(CGPoint)center
       attributes:(NSDictionary<NSString *, id> *)attrs {
    if (!text.length) return;
    CGSize size = [text sizeWithAttributes:attrs];
    CGRect rect = CGRectMake(round(center.x - size.width / 2.0),
                             round(center.y - size.height / 2.0),
                             ceil(size.width),
                             ceil(size.height));
    [text drawInRect:rect withAttributes:attrs];
}

#pragma mark - Drawing

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    CGFloat W = self.bounds.size.width;
    CGFloat H = self.bounds.size.height;
    if (W < 1.0 || H < 1.0) return;

    // Soft radial vignette only around the dial region so viewfinder stays clear.
    CGPoint center = [self dialCenter];
    CGFloat cx = center.x;
    CGFloat cy = center.y;
    CGFloat R = [self dialRadius];

    CGContextSaveGState(ctx);
    UIBezierPath *backdrop = [UIBezierPath bezierPathWithArcCenter:CGPointMake(cx, cy)
                                                            radius:R + 38.0
                                                        startAngle:(CGFloat)(185.0 * M_PI / 180.0)
                                                          endAngle:(CGFloat)(355.0 * M_PI / 180.0)
                                                         clockwise:YES];
    [backdrop addLineToPoint:CGPointMake(cx, cy + 28.0)];
    [backdrop closePath];
    [[UIColor colorWithWhite:0.0 alpha:0.42] setFill];
    [backdrop fill];
    CGContextRestoreGState(ctx);

    CGFloat startDeg = 200.0;
    CGFloat endDeg = 340.0;
    CGFloat startRad = (CGFloat)(startDeg * M_PI / 180.0);
    CGFloat endRad = (CGFloat)(endDeg * M_PI / 180.0);
    CGFloat scaleMax = (self.dialScaleMax > 1.0) ? self.dialScaleMax : 15.0;
    CGFloat logScale = (CGFloat)log((double)scaleMax);

    CGFloat (^angleForU)(CGFloat) = ^CGFloat(CGFloat u) {
        if (u < 0.0) u = 0.0;
        if (u > 1.0) u = 1.0;
        return startRad + (endRad - startRad) * u;
    };
    CGFloat (^uForFactor)(CGFloat) = ^CGFloat(CGFloat factor) {
        if (factor < 1.0) factor = 1.0;
        if (factor > scaleMax) factor = scaleMax;
        return (CGFloat)(log((double)factor) / (double)logScale);
    };

    CGFloat progress = uForFactor(self.factor);
    if (progress < 0.0) progress = 0.0;
    if (progress > 1.0) progress = 1.0;
    CGFloat knobAngle = angleForU(progress);
    CGPoint knob = CGPointMake(cx + R * (CGFloat)cos((double)knobAngle),
                               cy + R * (CGFloat)sin((double)knobAngle));

    // 1. Track arc.
    UIBezierPath *track = [UIBezierPath bezierPathWithArcCenter:CGPointMake(cx, cy)
                                                        radius:R
                                                    startAngle:startRad
                                                      endAngle:endRad
                                                     clockwise:YES];
    track.lineWidth = 4.0;
    track.lineCapStyle = kCGLineCapRound;
    [[UIColor colorWithWhite:1.0 alpha:0.28] setStroke];
    [track stroke];

    // 2. Yellow progress arc from 1x to active zoom.
    if (progress > 0.002) {
        UIBezierPath *prog = [UIBezierPath bezierPathWithArcCenter:CGPointMake(cx, cy)
                                                            radius:R
                                                        startAngle:startRad
                                                          endAngle:angleForU(progress)
                                                         clockwise:YES];
        prog.lineWidth = 4.0;
        prog.lineCapStyle = kCGLineCapRound;
        [CZDYellow() setStroke];
        [prog stroke];
    }

    // 3. Watch-style tick marks (41 ticks along arc).
    for (int i = 0; i <= 40; i++) {
        CGFloat u = (CGFloat)i / 40.0;
        CGFloat a = angleForU(u);
        BOOL major = (i % 4 == 0);
        CGFloat inner = R - (major ? 9.0 : 5.0);
        CGFloat outer = R + (major ? 5.0 : 2.5);
        CGContextSetLineWidth(ctx, major ? 1.8 : 1.0);
        CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:(major ? 0.78 : 0.40)].CGColor);
        CGContextMoveToPoint(ctx, cx + inner * (CGFloat)cos((double)a), cy + inner * (CGFloat)sin((double)a));
        CGContextAddLineToPoint(ctx, cx + outer * (CGFloat)cos((double)a), cy + outer * (CGFloat)sin((double)a));
        CGContextStrokePath(ctx);
    }

    // 4. Focal labels outside and mm labels inside.
    NSMutableParagraphStyle *mainStyle = [[NSMutableParagraphStyle alloc] init];
    mainStyle.alignment = NSTextAlignmentCenter;
    NSDictionary *mainAttrs = @{
        NSFontAttributeName : [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName : [UIColor colorWithWhite:1.0 alpha:0.94],
        NSParagraphStyleAttributeName : mainStyle
    };
    NSDictionary *mmAttrs = @{
        NSFontAttributeName : [UIFont boldSystemFontOfSize:8.0],
        NSForegroundColorAttributeName : [UIColor colorWithWhite:1.0 alpha:0.62],
        NSKernAttributeName : @(0.5),
        NSParagraphStyleAttributeName : mainStyle
    };

    CGFloat mainRadius = R + 21.0;
    CGFloat mmRadius = R - 32.0;

    struct { CGFloat u; __unsafe_unretained NSString *text; } mainLabels[4] = {
        { 0.0, @"1" },
        { (CGFloat)(log(3.0) / (double)logScale), @"3" },
        { (CGFloat)(log(4.9) / (double)logScale), @"4.9x" },
        { 1.0, @"15" }
    };
    for (int i = 0; i < 4; i++) {
        CGFloat a = angleForU(mainLabels[i].u);
        [self drawText:mainLabels[i].text
               atPoint:CGPointMake(cx + mainRadius * (CGFloat)cos((double)a), cy + mainRadius * (CGFloat)sin((double)a))
            attributes:mainAttrs];
    }

    struct { CGFloat u; __unsafe_unretained NSString *text; } mmLabels[2] = {
        { 0.0, @"26MM" },
        { (CGFloat)(log(3.0) / (double)logScale), @"77MM" }
    };
    for (int i = 0; i < 2; i++) {
        CGFloat a = angleForU(mmLabels[i].u);
        [self drawText:mmLabels[i].text
               atPoint:CGPointMake(cx + mmRadius * (CGFloat)cos((double)a), cy + mmRadius * (CGFloat)sin((double)a))
            attributes:mmAttrs];
    }

    // 5. Live focal readout inside the dial.
    NSInteger currentMM = (NSInteger)lround((double)(self.mmBase * self.factor));
    NSString *mmReadout = [NSString stringWithFormat:@"%ldMM", (long)currentMM];
    NSDictionary *readoutAttrs = @{
        NSFontAttributeName : [UIFont boldSystemFontOfSize:12.0],
        NSForegroundColorAttributeName : CZDYellow(),
        NSParagraphStyleAttributeName : mainStyle
    };
    [self drawText:mmReadout atPoint:CGPointMake(cx, cy - 20.0) attributes:readoutAttrs];

    NSDictionary *hintAttrs = @{
        NSFontAttributeName : [UIFont systemFontOfSize:8.5 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName : [UIColor colorWithWhite:1.0 alpha:0.55],
        NSKernAttributeName : @(0.8),
        NSParagraphStyleAttributeName : mainStyle
    };
    [self drawText:@"TURN TO ZOOM" atPoint:CGPointMake(cx, cy + 8.0) attributes:hintAttrs];

    // 6. Yellow knob + active zoom text.
    const CGFloat knobR = 14.0;
    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0.0, 2.0), 6.0, [UIColor colorWithWhite:0.0 alpha:0.42].CGColor);
    CGContextSetFillColorWithColor(ctx, CZDYellow().CGColor);
    CGContextFillEllipseInRect(ctx, CGRectMake(knob.x - knobR, knob.y - knobR, knobR * 2.0, knobR * 2.0));
    CGContextRestoreGState(ctx);

    CGContextSetLineWidth(ctx, 1.5);
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:0.0 alpha:0.22].CGColor);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(knob.x - knobR, knob.y - knobR, knobR * 2.0, knobR * 2.0));

    NSString *knobText = [self zoomTextForFactor:self.factor];
    CGFloat knobFontSize = (knobText.length > 4) ? 7.5 : ((knobText.length > 3) ? 8.5 : 9.5);
    NSDictionary *knobAttrs = @{
        NSFontAttributeName : [UIFont boldSystemFontOfSize:knobFontSize],
        NSForegroundColorAttributeName : [UIColor colorWithWhite:0.08 alpha:0.95],
        NSParagraphStyleAttributeName : mainStyle
    };
    [self drawText:knobText atPoint:knob attributes:knobAttrs];
}

@end
