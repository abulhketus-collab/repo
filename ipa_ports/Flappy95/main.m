// Flappy 95 — 60 FPS native iOS 10.0+ Flappy Bird port for iPhone 5s / A7
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>
#import <math.h>
#import <stdlib.h>

typedef struct {
    CGFloat x;
    CGFloat gapY;
    BOOL scored;
} F95Pipe;

@interface Flappy95View : UIView
@end

@implementation Flappy95View {
    CADisplayLink *_link;
    CFTimeInterval _lastTime;
    int _state; // 0=ready, 1=playing, 2=gameover
    CGFloat _birdY, _birdVY, _groundX, _cloudX;
    F95Pipe _pipes[4];
    NSInteger _score, _best;
    CGFloat _gapH, _pipeW, _pipeSpacing;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithRed:0.84 green:0.97 blue:0.90 alpha:1.0];
        _best = [[NSUserDefaults standardUserDefaults] integerForKey:@"f95_best"];
        [self resetGame];
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
    return self;
}

- (void)dealloc { [_link invalidate]; }

- (void)resetGame {
    CGFloat W = MAX(320.0, self.bounds.size.width);
    CGFloat H = MAX(480.0, self.bounds.size.height);
    _state = 0;
    _score = 0;
    _birdY = H * 0.44;
    _birdVY = 0;
    _pipeW = 54.0;
    _gapH = 136.0;
    _pipeSpacing = 196.0;
    for (int i = 0; i < 4; i++) {
        _pipes[i].x = W + 140.0 + i * _pipeSpacing;
        _pipes[i].gapY = 120.0 + arc4random_uniform((uint32_t)MAX(60, (int)(H - 340)));
        _pipes[i].scored = NO;
    }
    [self setNeedsDisplay];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_state == 0) {
        _state = 1;
        _birdVY = -335.0;
    } else if (_state == 1) {
        _birdVY = -335.0;
    } else {
        [self resetGame];
    }
}

- (void)step:(CADisplayLink *)link {
    if (_lastTime == 0) { _lastTime = link.timestamp; return; }
    CGFloat dt = (CGFloat)(link.timestamp - _lastTime);
    _lastTime = link.timestamp;
    if (dt > 0.05) dt = 0.05;

    CGFloat W = self.bounds.size.width;
    CGFloat H = self.bounds.size.height;
    CGFloat groundY = H - 72.0;
    CGFloat birdX = W * 0.28;
    CGFloat birdR = 14.0;

    if (_state == 0) {
        _groundX = fmod(_groundX - 110.0 * dt, 32.0);
        _cloudX = fmod(_cloudX - 24.0 * dt, W + 120.0);
        _birdY = H * 0.44 + sin(link.timestamp * 5.0) * 8.0;
        [self setNeedsDisplay];
        return;
    }
    if (_state == 2) return;

    _groundX = fmod(_groundX - 150.0 * dt, 32.0);
    _cloudX = fmod(_cloudX - 30.0 * dt, W + 120.0);
    _birdVY += 960.0 * dt;
    if (_birdVY > 540.0) _birdVY = 540.0;
    _birdY += _birdVY * dt;

    if (_birdY - birdR < 0) { _birdY = birdR; _birdVY = 0; }
    if (_birdY + birdR >= groundY) {
        _birdY = groundY - birdR;
        [self triggerGameOver];
        return;
    }

    CGFloat maxX = 0;
    for (int i = 0; i < 4; i++) if (_pipes[i].x > maxX) maxX = _pipes[i].x;

    for (int i = 0; i < 4; i++) {
        _pipes[i].x -= 150.0 * dt;
        if (!_pipes[i].scored && _pipes[i].x + _pipeW < birdX) {
            _pipes[i].scored = YES;
            _score++;
            if (_score > _best) {
                _best = _score;
                [[NSUserDefaults standardUserDefaults] setInteger:_best forKey:@"f95_best"];
            }
        }
        if (_pipes[i].x + _pipeW < -10) {
            _pipes[i].x = maxX + _pipeSpacing;
            maxX = _pipes[i].x;
            _pipes[i].gapY = 115.0 + arc4random_uniform((uint32_t)MAX(60, (int)(groundY - _gapH - 150)));
            _pipes[i].scored = NO;
        }
        // Collision check
        if (birdX + birdR - 2 > _pipes[i].x && birdX - birdR + 2 < _pipes[i].x + _pipeW) {
            if (_birdY - birdR + 2 < _pipes[i].gapY || _birdY + birdR - 2 > _pipes[i].gapY + _gapH) {
                [self triggerGameOver];
                return;
            }
        }
    }
    [self setNeedsDisplay];
}

- (void)triggerGameOver {
    _state = 2;
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat W = rect.size.width, H = rect.size.height;
    CGFloat groundY = H - 72.0;

    // Dreamy 90s white-mint sky gradient
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    NSArray *sky = @[ (__bridge id)[UIColor colorWithRed:0.95 green:1.0 blue:0.97 alpha:1.0].CGColor,
                      (__bridge id)[UIColor colorWithRed:0.74 green:0.94 blue:0.83 alpha:1.0].CGColor ];
    CGGradientRef g = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)sky, NULL);
    CGContextDrawLinearGradient(ctx, g, CGPointZero, CGPointMake(0, groundY), 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);

    // Soft clouds
    [[UIColor colorWithWhite:1.0 alpha:0.82] setFill];
    for (int i = 0; i < 4; i++) {
        CGFloat cx = fmod(_cloudX + i * 115.0 + W + 120.0, W + 120.0) - 60.0;
        CGFloat cy = 75.0 + (i % 3) * 48.0;
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(cx, cy, 68, 24) cornerRadius:12] fill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(cx + 14, cy - 10, 38, 22) cornerRadius:11] fill];
    }

    // Pipes
    for (int i = 0; i < 4; i++) {
        CGFloat px = _pipes[i].x, gy = _pipes[i].gapY;
        CGRect topBody = CGRectMake(px, 0, _pipeW, gy);
        CGRect topCap = CGRectMake(px - 4, gy - 20, _pipeW + 8, 20);
        CGRect botBody = CGRectMake(px, gy + _gapH, _pipeW, groundY - (gy + _gapH));
        CGRect botCap = CGRectMake(px - 4, gy + _gapH, _pipeW + 8, 20);

        [[UIColor colorWithRed:0.15 green:0.68 blue:0.39 alpha:1.0] setFill];
        CGContextFillRect(ctx, topBody); CGContextFillRect(ctx, botBody);
        [[UIColor colorWithRed:0.34 green:0.84 blue:0.55 alpha:1.0] setFill];
        CGContextFillRect(ctx, CGRectMake(px + 6, 0, 8, gy));
        CGContextFillRect(ctx, CGRectMake(px + 6, gy + _gapH, 8, groundY - (gy + _gapH)));

        [[UIColor colorWithRed:0.11 green:0.55 blue:0.31 alpha:1.0] setFill];
        CGContextFillRect(ctx, topCap); CGContextFillRect(ctx, botCap);
        [[UIColor colorWithRed:0.06 green:0.34 blue:0.18 alpha:1.0] setStroke];
        CGContextSetLineWidth(ctx, 2.0);
        CGContextStrokeRect(ctx, topBody); CGContextStrokeRect(ctx, topCap);
        CGContextStrokeRect(ctx, botBody); CGContextStrokeRect(ctx, botCap);
    }

    // Scrolling ground
    [[UIColor colorWithRed:0.88 green:0.96 blue:0.89 alpha:1.0] setFill];
    CGContextFillRect(ctx, CGRectMake(0, groundY, W, H - groundY));
    [[UIColor colorWithRed:0.18 green:0.72 blue:0.42 alpha:1.0] setFill];
    CGContextFillRect(ctx, CGRectMake(0, groundY, W, 14));
    [[UIColor colorWithRed:0.35 green:0.85 blue:0.56 alpha:1.0] setFill];
    for (CGFloat x = _groundX - 32; x < W + 32; x += 32) {
        CGContextFillRect(ctx, CGRectMake(x, groundY + 2, 16, 10));
    }

    // Bird
    CGFloat birdX = W * 0.28;
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, birdX, _birdY);
    CGFloat angle = fmax(-0.45, fmin(1.1, _birdVY / 450.0));
    CGContextRotateCTM(ctx, angle);
    [[UIColor colorWithRed:1.0 green:0.82 blue:0.18 alpha:1.0] setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-16, -13, 32, 26)] fill];
    [[UIColor colorWithRed:0.08 green:0.34 blue:0.18 alpha:1.0] setStroke];
    CGContextSetLineWidth(ctx, 2.0);
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-16, -13, 32, 26)] stroke];
    // Wing & eye & beak
    [[UIColor whiteColor] setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-10, -2, 14, 10)] fill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(3, -9, 9, 9)] fill];
    [[UIColor blackColor] setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(7, -6, 4, 4)] fill];
    [[UIColor colorWithRed:0.96 green:0.42 blue:0.16 alpha:1.0] setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(11, -1, 10, 7) cornerRadius:3] fill];
    CGContextRestoreGState(ctx);

    // Score HUD
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    NSString *sc = [NSString stringWithFormat:@"%ld", (long)_score];
    [sc drawInRect:CGRectMake(0, 36, W, 56) withAttributes:@{
        NSFontAttributeName: [UIFont boldSystemFontOfSize:44],
        NSForegroundColorAttributeName: [UIColor colorWithRed:0.06 green:0.34 blue:0.18 alpha:1.0],
        NSParagraphStyleAttributeName: ps
    }];

    if (_state != 1) {
        CGRect card = CGRectMake((W - 244)/2, H * 0.34, 244, 148);
        [[UIColor colorWithWhite:1.0 alpha:0.92] setFill];
        UIBezierPath *bp = [UIBezierPath bezierPathWithRoundedRect:card cornerRadius:16];
        [bp fill];
        [[UIColor colorWithRed:0.18 green:0.72 blue:0.42 alpha:1.0] setStroke];
        bp.lineWidth = 2.5;
        [bp stroke];

        NSString *hdr = (_state == 0) ? @"FLAPPY '95" : @"GAME OVER";
        [hdr drawInRect:CGRectMake(card.origin.x, card.origin.y + 18, card.size.width, 30) withAttributes:@{
            NSFontAttributeName: [UIFont boldSystemFontOfSize:24],
            NSForegroundColorAttributeName: [UIColor colorWithRed:0.09 green:0.46 blue:0.25 alpha:1.0],
            NSParagraphStyleAttributeName: ps
        }];
        NSString *info = (_state == 0)
            ? [NSString stringWithFormat:@"Рекорд: %ld\n\nНажмите чтобы лететь!", (long)_best]
            : [NSString stringWithFormat:@"Счёт: %ld   ·   Рекорд: %ld\n\nНажмите для новой игры", (long)_score, (long)_best];
        [info drawInRect:CGRectMake(card.origin.x + 12, card.origin.y + 60, card.size.width - 24, 72) withAttributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightMedium],
            NSForegroundColorAttributeName: [UIColor colorWithRed:0.16 green:0.42 blue:0.26 alpha:1.0],
            NSParagraphStyleAttributeName: ps
        }];
    }
}

@end

@interface Flappy95VC : UIViewController @end
@implementation Flappy95VC
- (void)viewDidLoad {
    [super viewDidLoad];
    Flappy95View *v = [[Flappy95View alloc] initWithFrame:self.view.bounds];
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
    self.window.rootViewController = [[Flappy95VC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
