// Snake 97 — Nokia 3310 Classic Green LCD Snake for iOS 10.0+
#import <UIKit/UIKit.h>
#import <stdlib.h>

static const int kGridW = 16;
static const int kGridH = 16;

@interface SnakeLCDView : UIView
@property (nonatomic, strong) NSArray<NSValue *> *snake;
@property (nonatomic, assign) CGPoint food;
@property (nonatomic, assign) BOOL dead;
@end

@implementation SnakeLCDView
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    // Classic Nokia 3310 pale mint-olive LCD
    [[UIColor colorWithRed:0.72 green:0.86 blue:0.64 alpha:1.0] setFill];
    CGContextFillRect(ctx, rect);
    CGFloat cs = floor(MIN(rect.size.width / kGridW, rect.size.height / kGridH));
    CGFloat ox = floor((rect.size.width - cs * kGridW) / 2.0);
    CGFloat oy = floor((rect.size.height - cs * kGridH) / 2.0);

    [[UIColor colorWithRed:0.10 green:0.22 blue:0.10 alpha:0.15] setStroke];
    CGContextSetLineWidth(ctx, 0.5);
    for (int i = 0; i <= kGridW; i++) { CGContextMoveToPoint(ctx, ox+i*cs, oy); CGContextAddLineToPoint(ctx, ox+i*cs, oy+kGridH*cs); }
    for (int j = 0; j <= kGridH; j++) { CGContextMoveToPoint(ctx, ox, oy+j*cs); CGContextAddLineToPoint(ctx, ox+kGridW*cs, oy+j*cs); }
    CGContextStrokePath(ctx);

    UIColor *pix = self.dead ? [UIColor colorWithRed:0.45 green:0.12 blue:0.12 alpha:1.0]
                             : [UIColor colorWithRed:0.08 green:0.20 blue:0.08 alpha:1.0];
    [pix setFill];
    for (NSUInteger i = 0; i < self.snake.count; i++) {
        CGPoint p = [self.snake[i] CGPointValue];
        CGFloat pad = (i == 0) ? 1.0 : 2.0;
        CGContextFillRect(ctx, CGRectMake(ox + p.x*cs + pad, oy + p.y*cs + pad, cs - pad*2, cs - pad*2));
    }
    // Food diamond
    [[UIColor colorWithRed:0.05 green:0.32 blue:0.12 alpha:1.0] setFill];
    CGFloat fx = ox + self.food.x * cs, fy = oy + self.food.y * cs;
    UIBezierPath *fp = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(fx + 3, fy + 3, cs - 6, cs - 6)];
    [fp fill];

    [[UIColor colorWithRed:0.08 green:0.22 blue:0.08 alpha:1.0] setStroke];
    CGContextSetLineWidth(ctx, 2.5);
    CGContextStrokeRect(ctx, CGRectMake(ox, oy, kGridW*cs, kGridH*cs));
}
@end

@interface Snake97VC : UIViewController @end
@implementation Snake97VC {
    NSMutableArray<NSValue *> *_snake;
    CGPoint _dir, _nextDir, _food;
    BOOL _dead, _wrapWalls;
    NSInteger _score, _best;
    NSTimer *_timer;
    UILabel *_hud;
    SnakeLCDView *_lcd;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.94 alpha:1.0];
    _best = [[NSUserDefaults standardUserDefaults] integerForKey:@"snake97_best"];
    _wrapWalls = YES;

    CGFloat W = self.view.bounds.size.width;
    _hud = [[UILabel alloc] initWithFrame:CGRectMake(14, 24, W - 28, 30)];
    _hud.font = [UIFont fontWithName:@"Menlo-Bold" size:13.5] ?: [UIFont boldSystemFontOfSize:13.5];
    _hud.textColor = [UIColor colorWithRed:0.07 green:0.36 blue:0.18 alpha:1.0];
    _hud.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:_hud];

    CGFloat lcdSize = MIN(W - 24, 296);
    _lcd = [[SnakeLCDView alloc] initWithFrame:CGRectMake((W - lcdSize)/2, 60, lcdSize, lcdSize)];
    _lcd.layer.cornerRadius = 10;
    _lcd.clipsToBounds = YES;
    _lcd.layer.borderWidth = 3;
    _lcd.layer.borderColor = [UIColor colorWithRed:0.16 green:0.65 blue:0.38 alpha:1.0].CGColor;
    [self.view addSubview:_lcd];

    // D-pad buttons
    CGFloat cy = CGRectGetMaxY(_lcd.frame) + 76;
    CGFloat cx = W / 2.0;
    [self addPadBtn:@"▲" frame:CGRectMake(cx - 32, cy - 64, 64, 52) tag:0];
    [self addPadBtn:@"▼" frame:CGRectMake(cx - 32, cy + 12, 64, 52) tag:1];
    [self addPadBtn:@"◀" frame:CGRectMake(cx - 102, cy - 26, 64, 52) tag:2];
    [self addPadBtn:@"▶" frame:CGRectMake(cx + 38, cy - 26, 64, 52) tag:3];

    UIButton *rst = [UIButton buttonWithType:UIButtonTypeSystem];
    rst.frame = CGRectMake(14, cy + 74, W/2 - 20, 36);
    rst.backgroundColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.39 alpha:1.0];
    rst.layer.cornerRadius = 10;
    [rst setTitle:@"ЗАНОВО" forState:UIControlStateNormal];
    [rst setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    rst.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [rst addTarget:self action:@selector(resetGame) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:rst];

    UIButton *wall = [UIButton buttonWithType:UIButtonTypeSystem];
    wall.frame = CGRectMake(W/2 + 6, cy + 74, W/2 - 20, 36);
    wall.backgroundColor = [UIColor whiteColor];
    wall.layer.cornerRadius = 10;
    wall.layer.borderWidth = 1.5;
    wall.layer.borderColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.39 alpha:1.0].CGColor;
    [wall setTitle:@"СТЕНЫ: ПРОХОД" forState:UIControlStateNormal];
    [wall setTitleColor:[UIColor colorWithRed:0.08 green:0.42 blue:0.22 alpha:1.0] forState:UIControlStateNormal];
    wall.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [wall addTarget:self action:@selector(toggleWalls:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:wall];

    UISwipeGestureRecognizerDirection ds[4] = {
        UISwipeGestureRecognizerDirectionUp, UISwipeGestureRecognizerDirectionDown,
        UISwipeGestureRecognizerDirectionLeft, UISwipeGestureRecognizerDirectionRight
    };
    for (int i = 0; i < 4; i++) {
        UISwipeGestureRecognizer *g = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swiped:)];
        g.direction = ds[i];
        [self.view addGestureRecognizer:g];
    }
    [self resetGame];
}

- (void)addPadBtn:(NSString *)t frame:(CGRect)f tag:(NSInteger)tag {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = f; b.tag = tag;
    b.backgroundColor = [UIColor whiteColor];
    b.layer.cornerRadius = 12;
    b.layer.borderWidth = 1.5;
    b.layer.borderColor = [UIColor colorWithRed:0.20 green:0.72 blue:0.44 alpha:0.8].CGColor;
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor colorWithRed:0.08 green:0.40 blue:0.20 alpha:1.0] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:22];
    [b addTarget:self action:@selector(padTap:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
}

- (void)toggleWalls:(UIButton *)b {
    _wrapWalls = !_wrapWalls;
    [b setTitle:_wrapWalls ? @"СТЕНЫ: ПРОХОД" : @"СТЕНЫ: ТВЁРДЫЕ" forState:UIControlStateNormal];
}

- (void)resetGame {
    [_timer invalidate];
    _snake = [NSMutableArray arrayWithObjects:
              [NSValue valueWithCGPoint:CGPointMake(8, 8)],
              [NSValue valueWithCGPoint:CGPointMake(7, 8)],
              [NSValue valueWithCGPoint:CGPointMake(6, 8)], nil];
    _dir = CGPointMake(1, 0); _nextDir = _dir; _score = 0; _dead = NO;
    [self spawnFood];
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.15 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [self syncUI];
}

- (void)spawnFood {
    for (int tries = 0; tries < 200; tries++) {
        CGPoint p = CGPointMake(arc4random_uniform(kGridW), arc4random_uniform(kGridH));
        BOOL hit = NO;
        for (NSValue *v in _snake) if (CGPointEqualToPoint([v CGPointValue], p)) { hit = YES; break; }
        if (!hit) { _food = p; return; }
    }
}

- (void)setWantedDir:(CGPoint)d {
    if (_dead) { [self resetGame]; return; }
    if (d.x == -_dir.x && d.y == -_dir.y) return;
    _nextDir = d;
}

- (void)padTap:(UIButton *)b {
    if (b.tag == 0) [self setWantedDir:CGPointMake(0, -1)];
    else if (b.tag == 1) [self setWantedDir:CGPointMake(0, 1)];
    else if (b.tag == 2) [self setWantedDir:CGPointMake(-1, 0)];
    else [self setWantedDir:CGPointMake(1, 0)];
}

- (void)swiped:(UISwipeGestureRecognizer *)g {
    if (g.direction == UISwipeGestureRecognizerDirectionUp) [self setWantedDir:CGPointMake(0, -1)];
    else if (g.direction == UISwipeGestureRecognizerDirectionDown) [self setWantedDir:CGPointMake(0, 1)];
    else if (g.direction == UISwipeGestureRecognizerDirectionLeft) [self setWantedDir:CGPointMake(-1, 0)];
    else [self setWantedDir:CGPointMake(1, 0)];
}

- (void)tick {
    if (_dead) return;
    _dir = _nextDir;
    CGPoint head = [_snake[0] CGPointValue];
    CGPoint nxt = CGPointMake(head.x + _dir.x, head.y + _dir.y);
    if (_wrapWalls) {
        if (nxt.x < 0) nxt.x = kGridW - 1; else if (nxt.x >= kGridW) nxt.x = 0;
        if (nxt.y < 0) nxt.y = kGridH - 1; else if (nxt.y >= kGridH) nxt.y = 0;
    } else if (nxt.x < 0 || nxt.x >= kGridW || nxt.y < 0 || nxt.y >= kGridH) {
        _dead = YES; [_timer invalidate]; [self syncUI]; return;
    }
    for (NSValue *v in _snake) {
        if (CGPointEqualToPoint([v CGPointValue], nxt)) { _dead = YES; [_timer invalidate]; [self syncUI]; return; }
    }
    [_snake insertObject:[NSValue valueWithCGPoint:nxt] atIndex:0];
    if (CGPointEqualToPoint(nxt, _food)) {
        _score += 10;
        if (_score > _best) {
            _best = _score;
            [[NSUserDefaults standardUserDefaults] setInteger:_best forKey:@"snake97_best"];
        }
        [self spawnFood];
    } else {
        [_snake removeLastObject];
    }
    [self syncUI];
}

- (void)syncUI {
    _lcd.snake = _snake; _lcd.food = _food; _lcd.dead = _dead;
    [_lcd setNeedsDisplay];
    _hud.text = _dead
        ? [NSString stringWithFormat:@"GAME OVER · Счёт %ld · Рекорд %ld", (long)_score, (long)_best]
        : [NSString stringWithFormat:@"SNAKE '97  ·  Счёт: %ld  ·  Рекорд: %ld", (long)_score, (long)_best];
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[Snake97VC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
