// Pong 95 — 60 FPS 1P vs AI & 2P Split-Screen Touch Pong for iOS 10.0+
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>

@interface PongView : UIView
@property (nonatomic, assign) BOOL twoPlayer;
- (void)resetMatch;
@end

@implementation PongView {
    CADisplayLink *_link;
    CFTimeInterval _lastT;
    CGFloat _p1X, _p2X, _bx, _by, _vx, _vy, _pw;
    int _s1, _s2;
    BOOL _over;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.multipleTouchEnabled = YES;
        self.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
        _pw = 78.0;
        [self resetMatch];
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
    return self;
}
- (void)dealloc { [_link invalidate]; }

- (void)resetMatch {
    CGFloat W = MAX(320.0, self.bounds.size.width);
    _p1X = W / 2.0; _p2X = W / 2.0; _s1 = 0; _s2 = 0; _over = NO;
    [self serveBall:1];
}

- (void)serveBall:(int)dir {
    CGFloat W = MAX(320.0, self.bounds.size.width), H = MAX(480.0, self.bounds.size.height);
    _bx = W / 2.0; _by = H / 2.0;
    _vx = 155.0 * ((arc4random_uniform(2) == 0) ? 1 : -1);
    _vy = 245.0 * dir;
}

- (void)handleTouches:(NSSet<UITouch *> *)touches {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    for (UITouch *t in touches) {
        CGPoint p = [t locationInView:self];
        CGFloat x = fmax(_pw/2 + 8, fmin(W - _pw/2 - 8, p.x));
        if (p.y > H * 0.5 || !self.twoPlayer) _p1X = x;
        else _p2X = x;
    }
}
- (void)touchesBegan:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if (_over) [self resetMatch]; else [self handleTouches:t]; }
- (void)touchesMoved:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self handleTouches:t]; }

- (void)step:(CADisplayLink *)link {
    if (_lastT == 0) { _lastT = link.timestamp; return; }
    CGFloat dt = (CGFloat)fmin(0.04, link.timestamp - _lastT);
    _lastT = link.timestamp;
    if (_over) { [self setNeedsDisplay]; return; }

    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    CGFloat topY = 72.0, botY = H - 56.0, r = 9.0;

    if (!self.twoPlayer) {
        CGFloat diff = _bx - _p2X;
        CGFloat step = fmax(-210.0 * dt, fmin(210.0 * dt, diff));
        _p2X = fmax(_pw/2 + 8, fmin(W - _pw/2 - 8, _p2X + step));
    }

    _bx += _vx * dt; _by += _vy * dt;
    if (_bx - r < 8) { _bx = 8 + r; _vx = fabs(_vx); }
    if (_bx + r > W - 8) { _bx = W - 8 - r; _vx = -fabs(_vx); }

    if (_vy > 0 && _by + r >= botY && _by - r <= botY + 14 && fabs(_bx - _p1X) <= _pw/2 + 6) {
        CGFloat off = (_bx - _p1X) / (_pw/2);
        CGFloat spd = fmin(520.0, hypot(_vx, _vy) * 1.05);
        _vx = spd * sin(off * 1.05); _vy = -fabs(spd * cos(off * 1.05)); _by = botY - r - 1;
    }
    if (_vy < 0 && _by - r <= topY + 14 && _by + r >= topY && fabs(_bx - _p2X) <= _pw/2 + 6) {
        CGFloat off = (_bx - _p2X) / (_pw/2);
        CGFloat spd = fmin(520.0, hypot(_vx, _vy) * 1.05);
        _vx = spd * sin(off * 1.05); _vy = fabs(spd * cos(off * 1.05)); _by = topY + 15 + r;
    }

    if (_by < topY - 24) { _s1++; if (_s1 >= 7) _over = YES; else [self serveBall:1]; }
    else if (_by > botY + 34) { _s2++; if (_s2 >= 7) _over = YES; else [self serveBall:-1]; }
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat W = rect.size.width, H = rect.size.height;
    CGFloat topY = 72.0, botY = H - 56.0;

    [[UIColor whiteColor] setFill];
    CGContextFillRect(ctx, CGRectMake(8, 56, W - 16, H - 96));
    [[UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0] setStroke];
    CGContextSetLineWidth(ctx, 2.0);
    CGContextStrokeRect(ctx, CGRectMake(8, 56, W - 16, H - 96));

    // Center dashed net
    CGFloat dash[2] = {8, 8};
    CGContextSetLineDash(ctx, 0, dash, 2);
    CGContextMoveToPoint(ctx, 12, H/2); CGContextAddLineToPoint(ctx, W - 12, H/2);
    CGContextStrokePath(ctx);
    CGContextSetLineDash(ctx, 0, NULL, 0);

    // Paddles & Ball
    [[UIColor colorWithRed:0.14 green:0.65 blue:0.38 alpha:1.0] setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(_p1X - _pw/2, botY, _pw, 14) cornerRadius:7] fill];
    [[UIColor colorWithRed:0.20 green:0.55 blue:0.78 alpha:1.0] setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(_p2X - _pw/2, topY, _pw, 14) cornerRadius:7] fill];
    [[UIColor colorWithRed:0.06 green:0.34 blue:0.18 alpha:1.0] setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(_bx - 9, _by - 9, 18, 18)] fill];

    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init]; ps.alignment = NSTextAlignmentCenter;
    NSString *sc = [NSString stringWithFormat:@"%d  :  %d", _s2, _s1];
    [sc drawInRect:CGRectMake(0, H/2 - 26, W, 52) withAttributes:@{
        NSFontAttributeName: [UIFont boldSystemFontOfSize:34],
        NSForegroundColorAttributeName: [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:0.28],
        NSParagraphStyleAttributeName: ps
    }];
    if (_over) {
        NSString *w = (_s1 >= 7) ? @"ИГРОК 1 ПОБЕДИЛ!\nНажмите для новой партии"
                                 : (self.twoPlayer ? @"ИГРОК 2 ПОБЕДИЛ!\nНажмите для новой партии" : @"AI ПОБЕДИЛ!\nНажмите для новой партии");
        [w drawInRect:CGRectMake(20, H/2 - 36, W - 40, 72) withAttributes:@{
            NSFontAttributeName: [UIFont boldSystemFontOfSize:17],
            NSForegroundColorAttributeName: [UIColor colorWithRed:0.06 green:0.35 blue:0.18 alpha:1.0],
            NSParagraphStyleAttributeName: ps
        }];
    }
}
@end

@interface PongVC : UIViewController @end
@implementation PongVC { PongView *_pv; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (void)viewDidLoad {
    [super viewDidLoad];
    _pv = [[PongView alloc] initWithFrame:self.view.bounds];
    _pv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_pv];
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"1P vs AI", @"2P DUEL"]];
    seg.frame = CGRectMake((self.view.bounds.size.width - 190)/2, 16, 190, 30);
    seg.selectedSegmentIndex = 0;
    seg.tintColor = [UIColor colorWithRed:0.14 green:0.65 blue:0.38 alpha:1.0];
    [seg addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:seg];
}
- (void)modeChanged:(UISegmentedControl *)s { _pv.twoPlayer = (s.selectedSegmentIndex == 1); [_pv resetMatch]; }
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[PongVC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
