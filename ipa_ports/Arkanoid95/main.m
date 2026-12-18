// Arkanoid 95 — 60 FPS Brick Breaker Arcade for iPhone 5s / iOS 10.0+
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <stdlib.h>

#define BR_ROWS 7
#define BR_COLS 8

@interface ArkanoidView : UIView @end
@implementation ArkanoidView {
    CADisplayLink *_link;
    CFTimeInterval _lastT;
    int _bricks[BR_ROWS][BR_COLS];
    CGFloat _padX, _padW, _ballX, _ballY, _vx, _vy;
    NSInteger _score, _best, _lives, _level;
    BOOL _launched, _over;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
        _best = [[NSUserDefaults standardUserDefaults] integerForKey:@"ark95_best"];
        [self startNewGame];
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
    return self;
}
- (void)dealloc { [_link invalidate]; }

- (void)startNewGame {
    _score = 0; _lives = 3; _level = 1; _over = NO;
    [self setupLevel:_level];
}

- (void)setupLevel:(NSInteger)lvl {
    CGFloat W = MAX(320.0, self.bounds.size.width);
    _padW = 78.0;
    _padX = W / 2.0;
    _launched = NO;
    for (int r = 0; r < BR_ROWS; r++) {
        for (int c = 0; c < BR_COLS; c++) {
            int hp = 1;
            if (lvl % 3 == 2 && (r + c) % 2 == 0) hp = 2;
            else if (lvl % 3 == 0 && (c == 0 || c == BR_COLS-1 || r == 0)) hp = 2;
            else if (r == 0) hp = 2;
            _bricks[r][c] = hp;
        }
    }
    [self resetBall];
}

- (void)resetBall {
    CGFloat H = MAX(480.0, self.bounds.size.height);
    _ballX = _padX;
    _ballY = H - 86.0;
    CGFloat spd = 260.0 + _level * 22.0;
    _vx = spd * 0.62;
    _vy = -spd * 0.78;
    _launched = NO;
}

- (void)movePaddleToX:(CGFloat)x {
    CGFloat W = self.bounds.size.width;
    _padX = fmax(_padW/2 + 6, fmin(W - _padW/2 - 6, x));
    if (!_launched) _ballX = _padX;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint p = [[touches anyObject] locationInView:self];
    if (_over) { [self startNewGame]; return; }
    [self movePaddleToX:p.x];
    _launched = YES;
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self movePaddleToX:[[touches anyObject] locationInView:self].x];
}

- (void)step:(CADisplayLink *)link {
    if (_lastT == 0) { _lastT = link.timestamp; return; }
    CGFloat dt = (CGFloat)(link.timestamp - _lastT);
    _lastT = link.timestamp;
    if (dt > 0.04) dt = 0.04;
    if (!_launched || _over) { [self setNeedsDisplay]; return; }

    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    CGFloat rBall = 8.0, padY = H - 72.0;
    _ballX += _vx * dt;
    _ballY += _vy * dt;

    if (_ballX - rBall < 6) { _ballX = 6 + rBall; _vx = fabs(_vx); }
    if (_ballX + rBall > W - 6) { _ballX = W - 6 - rBall; _vx = -fabs(_vx); }
    if (_ballY - rBall < 62) { _ballY = 62 + rBall; _vy = fabs(_vy); }

    // Paddle bounce
    if (_vy > 0 && _ballY + rBall >= padY && _ballY - rBall <= padY + 14 &&
        _ballX >= _padX - _padW/2 - 4 && _ballX <= _padX + _padW/2 + 4) {
        CGFloat offset = (_ballX - _padX) / (_padW / 2.0);
        CGFloat spd = hypot(_vx, _vy);
        CGFloat angle = offset * 1.15;
        _vx = spd * sin(angle);
        _vy = -fabs(spd * cos(angle));
        _ballY = padY - rBall - 1;
    }

    // Brick collision
    CGFloat bw = (W - 24.0) / BR_COLS, bh = 22.0, topY = 78.0;
    int alive = 0;
    for (int r = 0; r < BR_ROWS; r++) {
        for (int c = 0; c < BR_COLS; c++) {
            if (_bricks[r][c] <= 0) continue;
            alive++;
            CGRect br = CGRectMake(12 + c*bw + 2, topY + r*bh + 2, bw - 4, bh - 4);
            if (_ballX + rBall > br.origin.x && _ballX - rBall < CGRectGetMaxX(br) &&
                _ballY + rBall > br.origin.y && _ballY - rBall < CGRectGetMaxY(br)) {
                _bricks[r][c]--;
                _vy = -_vy;
                _score += (_bricks[r][c] == 0) ? 20 : 10;
                if (_score > _best) {
                    _best = _score;
                    [[NSUserDefaults standardUserDefaults] setInteger:_best forKey:@"ark95_best"];
                }
                break;
            }
        }
    }
    if (alive == 0) {
        _level++;
        [self setupLevel:_level];
    } else if (_ballY > H + 20) {
        _lives--;
        if (_lives <= 0) _over = YES;
        else [self resetBall];
    }
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat W = rect.size.width, H = rect.size.height;
    CGFloat padY = H - 72.0;

    // Header
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    NSString *hud = [NSString stringWithFormat:@"ARKANOID '95 · Счёт:%ld  Ур:%ld  ♥%ld  Рекорд:%ld",
                     (long)_score, (long)_level, (long)_lives, (long)_best];
    [hud drawInRect:CGRectMake(6, 26, W - 12, 24) withAttributes:@{
        NSFontAttributeName: [UIFont boldSystemFontOfSize:11.5],
        NSForegroundColorAttributeName: [UIColor colorWithRed:0.06 green:0.36 blue:0.20 alpha:1.0],
        NSParagraphStyleAttributeName: ps
    }];

    // Arena frame
    [[UIColor whiteColor] setFill];
    CGContextFillRect(ctx, CGRectMake(6, 58, W - 12, H - 72));
    [[UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0] setStroke];
    CGContextSetLineWidth(ctx, 2.0);
    CGContextStrokeRect(ctx, CGRectMake(6, 58, W - 12, H - 72));

    // Bricks
    CGFloat bw = (W - 24.0) / BR_COLS, bh = 22.0, topY = 78.0;
    for (int r = 0; r < BR_ROWS; r++) {
        UIColor *col = [UIColor colorWithHue:(0.32 + r * 0.045) saturation:0.68 brightness:0.78 alpha:1.0];
        for (int c = 0; c < BR_COLS; c++) {
            int hp = _bricks[r][c];
            if (hp <= 0) continue;
            CGRect br = CGRectMake(12 + c*bw + 2, topY + r*bh + 2, bw - 4, bh - 4);
            [(hp > 1 ? [UIColor colorWithRed:0.08 green:0.46 blue:0.26 alpha:1.0] : col) setFill];
            [[UIBezierPath bezierPathWithRoundedRect:br cornerRadius:4] fill];
            [[UIColor colorWithWhite:1.0 alpha:0.38] setFill];
            CGContextFillRect(ctx, CGRectMake(br.origin.x + 2, br.origin.y + 1, br.size.width - 4, 4));
        }
    }

    // Paddle
    [[UIColor colorWithRed:0.12 green:0.64 blue:0.36 alpha:1.0] setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(_padX - _padW/2, padY, _padW, 13) cornerRadius:6.5] fill];

    // Ball
    [[UIColor colorWithRed:0.06 green:0.34 blue:0.18 alpha:1.0] setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(_ballX - 8, _ballY - 8, 16, 16)] fill];

    if (_over) {
        CGRect box = CGRectMake((W - 230)/2, H*0.42, 230, 100);
        [[UIColor colorWithWhite:1.0 alpha:0.94] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:14] fill];
        [[UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0] setStroke];
        [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:14] stroke];
        NSString *t = [NSString stringWithFormat:@"GAME OVER\nСчёт: %ld\nНажмите чтобы сыграть снова", (long)_score];
        [t drawInRect:CGRectInset(box, 10, 16) withAttributes:@{
            NSFontAttributeName: [UIFont boldSystemFontOfSize:14],
            NSForegroundColorAttributeName: [UIColor colorWithRed:0.07 green:0.38 blue:0.20 alpha:1.0],
            NSParagraphStyleAttributeName: ps
        }];
    }
}
@end

@interface ArkVC : UIViewController @end
@implementation ArkVC
- (void)viewDidLoad {
    [super viewDidLoad];
    ArkanoidView *v = [[ArkanoidView alloc] initWithFrame:self.view.bounds];
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:v];
}
- (BOOL)prefersStatusBarHidden { return YES; }
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[ArkVC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
