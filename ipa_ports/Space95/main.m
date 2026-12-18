// Space 95 — 60 FPS Retro Space Invaders Arcade for iPhone 5s / iOS 10.0+
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <stdlib.h>

typedef struct { CGFloat x, y; BOOL alive; int kind; } Alien;
typedef struct { CGFloat x, y; BOOL active; } Bullet;

@interface Space95View : UIView @end
@implementation Space95View {
    CADisplayLink *_link;
    CFTimeInterval _lastT, _fireCD, _enemyCD;
    CGFloat _shipX, _alienDir, _alienSpd;
    Alien _aliens[24];
    Bullet _pBullets[8], _eBullets[6];
    NSInteger _score, _best, _lives, _wave;
    BOOL _over;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
        _best = [[NSUserDefaults standardUserDefaults] integerForKey:@"space95_best"];
        [self startNew];
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
    return self;
}
- (void)dealloc { [_link invalidate]; }

- (void)startNew {
    _score = 0; _lives = 3; _wave = 1; _over = NO;
    _shipX = MAX(160.0, self.bounds.size.width / 2.0);
    [self spawnWave];
}

- (void)spawnWave {
    CGFloat W = MAX(320.0, self.bounds.size.width);
    CGFloat gap = (W - 60.0) / 6.0;
    for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 6; c++) {
            int i = r * 6 + c;
            _aliens[i].x = 34.0 + c * gap;
            _aliens[i].y = 84.0 + r * 36.0;
            _aliens[i].alive = YES;
            _aliens[i].kind = r;
        }
    }
    _alienDir = 1.0;
    _alienSpd = 38.0 + _wave * 11.0;
    memset(_pBullets, 0, sizeof(_pBullets));
    memset(_eBullets, 0, sizeof(_eBullets));
}

- (void)touchesBegan:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e {
    if (_over) { [self startNew]; return; }
    _shipX = [[t anyObject] locationInView:self].x;
}
- (void)touchesMoved:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e {
    CGFloat W = self.bounds.size.width;
    _shipX = fmax(24, fmin(W - 24, [[t anyObject] locationInView:self].x));
}

- (void)step:(CADisplayLink *)link {
    if (_lastT == 0) { _lastT = link.timestamp; return; }
    CGFloat dt = (CGFloat)fmin(0.04, link.timestamp - _lastT);
    _lastT = link.timestamp;
    if (_over) { [self setNeedsDisplay]; return; }

    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    CGFloat shipY = H - 68.0;

    // Auto-fire player laser
    _fireCD -= dt;
    if (_fireCD <= 0) {
        _fireCD = 0.28;
        for (int i = 0; i < 8; i++) if (!_pBullets[i].active) {
            _pBullets[i].x = _shipX; _pBullets[i].y = shipY - 16; _pBullets[i].active = YES; break;
        }
    }

    // Move aliens
    BOOL flip = NO;
    int alive = 0;
    for (int i = 0; i < 24; i++) {
        if (!_aliens[i].alive) continue;
        alive++;
        _aliens[i].x += _alienDir * _alienSpd * dt;
        if (_aliens[i].x < 22 || _aliens[i].x > W - 22) flip = YES;
        if (_aliens[i].y > shipY - 26) _over = YES;
    }
    if (flip) {
        _alienDir = -_alienDir;
        for (int i = 0; i < 24; i++) if (_aliens[i].alive) _aliens[i].y += 16.0;
    }
    if (alive == 0) { _wave++; [self spawnWave]; return; }

    // Enemy shot
    _enemyCD -= dt;
    if (_enemyCD <= 0) {
        _enemyCD = fmax(0.35, 1.15 - _wave * 0.08);
        int pick = arc4random_uniform(24);
        for (int k = 0; k < 24; k++) {
            int idx = (pick + k) % 24;
            if (_aliens[idx].alive) {
                for (int b = 0; b < 6; b++) if (!_eBullets[b].active) {
                    _eBullets[b].x = _aliens[idx].x; _eBullets[b].y = _aliens[idx].y + 12; _eBullets[b].active = YES; break;
                }
                break;
            }
        }
    }

    // Update bullets
    for (int i = 0; i < 8; i++) {
        if (!_pBullets[i].active) continue;
        _pBullets[i].y -= 420.0 * dt;
        if (_pBullets[i].y < 52) { _pBullets[i].active = NO; continue; }
        for (int a = 0; a < 24; a++) {
            if (_aliens[a].alive && fabs(_pBullets[i].x - _aliens[a].x) < 16 && fabs(_pBullets[i].y - _aliens[a].y) < 13) {
                _aliens[a].alive = NO; _pBullets[i].active = NO;
                _score += (4 - _aliens[a].kind) * 10;
                if (_score > _best) {
                    _best = _score;
                    [[NSUserDefaults standardUserDefaults] setInteger:_best forKey:@"space95_best"];
                }
                break;
            }
        }
    }
    for (int i = 0; i < 6; i++) {
        if (!_eBullets[i].active) continue;
        _eBullets[i].y += (210.0 + _wave * 15.0) * dt;
        if (_eBullets[i].y > H) { _eBullets[i].active = NO; continue; }
        if (fabs(_eBullets[i].x - _shipX) < 18 && fabs(_eBullets[i].y - shipY) < 14) {
            _eBullets[i].active = NO;
            _lives--;
            if (_lives <= 0) _over = YES;
        }
    }
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat W = rect.size.width, H = rect.size.height;
    CGFloat shipY = H - 68.0;

    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init]; ps.alignment = NSTextAlignmentCenter;
    NSString *hud = [NSString stringWithFormat:@"SPACE '95 · Счёт:%ld  Волна:%ld  ♥%ld  Рекорд:%ld",
                     (long)_score, (long)_wave, (long)_lives, (long)_best];
    [hud drawInRect:CGRectMake(6, 20, W - 12, 24) withAttributes:@{
        NSFontAttributeName: [UIFont boldSystemFontOfSize:11.5],
        NSForegroundColorAttributeName: [UIColor colorWithRed:0.06 green:0.36 blue:0.18 alpha:1.0],
        NSParagraphStyleAttributeName: ps
    }];

    [[UIColor whiteColor] setFill];
    CGContextFillRect(ctx, CGRectMake(8, 48, W - 16, H - 62));
    [[UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0] setStroke];
    CGContextSetLineWidth(ctx, 2.0);
    CGContextStrokeRect(ctx, CGRectMake(8, 48, W - 16, H - 62));

    // Aliens
    for (int i = 0; i < 24; i++) {
        if (!_aliens[i].alive) continue;
        CGFloat ax = _aliens[i].x, ay = _aliens[i].y;
        UIColor *c = [UIColor colorWithRed:0.12 + _aliens[i].kind*0.04 green:0.62 - _aliens[i].kind*0.06 blue:0.36 + _aliens[i].kind*0.08 alpha:1.0];
        [c setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(ax - 13, ay - 9, 26, 18) cornerRadius:5] fill];
        [[UIColor whiteColor] setFill];
        CGContextFillRect(ctx, CGRectMake(ax - 7, ay - 3, 4, 4));
        CGContextFillRect(ctx, CGRectMake(ax + 3, ay - 3, 4, 4));
    }

    // Player ship
    [[UIColor colorWithRed:0.10 green:0.56 blue:0.32 alpha:1.0] setFill];
    UIBezierPath *sp = [UIBezierPath bezierPath];
    [sp moveToPoint:CGPointMake(_shipX, shipY - 16)];
    [sp addLineToPoint:CGPointMake(_shipX + 18, shipY + 10)];
    [sp addLineToPoint:CGPointMake(_shipX - 18, shipY + 10)];
    [sp closePath]; [sp fill];

    // Bullets
    [[UIColor colorWithRed:0.14 green:0.74 blue:0.42 alpha:1.0] setFill];
    for (int i = 0; i < 8; i++) if (_pBullets[i].active) CGContextFillRect(ctx, CGRectMake(_pBullets[i].x - 2, _pBullets[i].y - 6, 4, 12));
    [[UIColor colorWithRed:0.90 green:0.25 blue:0.25 alpha:1.0] setFill];
    for (int i = 0; i < 6; i++) if (_eBullets[i].active) CGContextFillRect(ctx, CGRectMake(_eBullets[i].x - 2.5, _eBullets[i].y - 5, 5, 10));

    if (_over) {
        CGRect box = CGRectMake((W - 230)/2, H*0.42, 230, 96);
        [[UIColor colorWithWhite:1.0 alpha:0.94] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:14] fill];
        [[UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0] setStroke];
        [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:14] stroke];
        NSString *t = [NSString stringWithFormat:@"GAME OVER\nСчёт: %ld\nНажмите чтобы начать заново", (long)_score];
        [t drawInRect:CGRectInset(box, 10, 14) withAttributes:@{
            NSFontAttributeName: [UIFont boldSystemFontOfSize:14],
            NSForegroundColorAttributeName: [UIColor colorWithRed:0.06 green:0.35 blue:0.18 alpha:1.0],
            NSParagraphStyleAttributeName: ps
        }];
    }
}
@end

@interface SpaceVC : UIViewController @end
@implementation SpaceVC
- (BOOL)prefersStatusBarHidden { return YES; }
- (void)viewDidLoad {
    [super viewDidLoad];
    Space95View *v = [[Space95View alloc] initWithFrame:self.view.bounds];
    v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:v];
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[SpaceVC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
