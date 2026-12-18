// RayDoom 95 — Real 60 FPS 3D Wolfenstein/Doom DDA Raycaster FPS for iPhone 5s / iOS 10.0+
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <stdint.h>
#import <string.h>

#define MAP_W 16
#define MAP_H 16
#define FB_W  160
#define FB_H  112
#define MAX_ENEMIES 6

static const uint8_t kWorldMap[MAP_H][MAP_W] = {
    {1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1},
    {1,0,0,0,0,0,2,0,0,0,0,0,3,0,0,1},
    {1,0,0,0,0,0,2,0,0,2,2,0,3,0,0,1},
    {1,0,0,2,2,0,0,0,0,2,0,0,0,0,0,1},
    {1,0,0,2,0,0,0,0,0,0,0,0,3,3,0,1},
    {1,0,0,0,0,0,3,3,0,0,0,0,0,0,0,1},
    {1,2,2,0,0,0,3,0,0,0,2,2,2,0,0,1},
    {1,0,0,0,0,0,0,0,0,0,2,0,0,0,0,1},
    {1,0,0,3,0,0,0,0,0,0,0,0,0,2,0,1},
    {1,0,0,3,0,2,2,0,0,3,0,0,0,2,0,1},
    {1,0,0,0,0,2,0,0,0,3,0,0,0,0,0,1},
    {1,0,2,2,0,0,0,0,0,3,3,0,0,0,0,1},
    {1,0,2,0,0,0,0,0,0,0,0,0,2,2,0,1},
    {1,0,0,0,0,3,3,0,0,0,0,0,2,0,0,1},
    {1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1},
    {1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1}
};

typedef struct { double x, y; int hp; BOOL alive; } Enemy;

@interface RayDoomVC : UIViewController @end
@implementation RayDoomVC {
    CADisplayLink *_link;
    CFTimeInterval _lastT;
    UIImageView *_screen;
    UILabel *_hud;
    uint32_t _fb[FB_W * FB_H];
    double _zbuf[FB_W];
    double _px, _py, _dirX, _dirY, _planeX, _planeY;
    Enemy _enemies[MAX_ENEMIES];
    int _hp, _kills, _flashTicks;
    BOOL _moveFwd, _moveBack, _turnLeft, _turnRight;
}

- (BOOL)prefersStatusBarHidden { return YES; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.91 green:0.98 blue:0.93 alpha:1.0];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    _hud = [[UILabel alloc] initWithFrame:CGRectMake(10, 12, W - 20, 26)];
    _hud.font = [UIFont fontWithName:@"Menlo-Bold" size:12.5] ?: [UIFont boldSystemFontOfSize:12.5];
    _hud.textColor = [UIColor colorWithRed:0.06 green:0.35 blue:0.18 alpha:1.0];
    _hud.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:_hud];

    CGFloat screenH = MIN(H * 0.56, W * 0.92);
    _screen = [[UIImageView alloc] initWithFrame:CGRectMake(8, 42, W - 16, screenH)];
    _screen.contentMode = UIViewContentModeScaleToFill;
    _screen.layer.magnificationFilter = kCAFilterNearest;
    _screen.layer.cornerRadius = 10;
    _screen.clipsToBounds = YES;
    _screen.layer.borderWidth = 2.5;
    _screen.layer.borderColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0].CGColor;
    [self.view addSubview:_screen];

    CGFloat cy = CGRectGetMaxY(_screen.frame) + 84;
    [self addHoldBtn:@"▲" frame:CGRectMake(64, cy - 60, 56, 52) tag:1];
    [self addHoldBtn:@"▼" frame:CGRectMake(64, cy + 8, 56, 52) tag:2];
    [self addHoldBtn:@"◀" frame:CGRectMake(8, cy - 26, 54, 52) tag:3];
    [self addHoldBtn:@"▶" frame:CGRectMake(122, cy - 26, 54, 52) tag:4];

    UIButton *fire = [UIButton buttonWithType:UIButtonTypeCustom];
    fire.frame = CGRectMake(W - 118, cy - 38, 106, 76);
    fire.backgroundColor = [UIColor colorWithRed:0.14 green:0.66 blue:0.38 alpha:1.0];
    fire.layer.cornerRadius = 16;
    [fire setTitle:@"🔥 FIRE" forState:UIControlStateNormal];
    [fire setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    fire.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    [fire addTarget:self action:@selector(fireWeapon) forControlEvents:UIControlEventTouchDown];
    [self.view addSubview:fire];

    UIButton *rst = [UIButton buttonWithType:UIButtonTypeSystem];
    rst.frame = CGRectMake(W - 118, cy + 46, 106, 32);
    rst.backgroundColor = [UIColor whiteColor];
    rst.layer.cornerRadius = 8;
    rst.layer.borderWidth = 1.2;
    rst.layer.borderColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0].CGColor;
    [rst setTitle:@"ЗАНОВО" forState:UIControlStateNormal];
    [rst setTitleColor:[UIColor colorWithRed:0.08 green:0.42 blue:0.22 alpha:1.0] forState:UIControlStateNormal];
    rst.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [rst addTarget:self action:@selector(resetLevel) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:rst];

    [self resetLevel];
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
- (void)dealloc { [_link invalidate]; }

- (void)addHoldBtn:(NSString *)t frame:(CGRect)f tag:(NSInteger)tag {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = f; b.tag = tag;
    b.backgroundColor = [UIColor whiteColor];
    b.layer.cornerRadius = 12;
    b.layer.borderWidth = 1.5;
    b.layer.borderColor = [UIColor colorWithRed:0.18 green:0.70 blue:0.42 alpha:0.8].CGColor;
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor colorWithRed:0.06 green:0.36 blue:0.19 alpha:1.0] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:22];
    [b addTarget:self action:@selector(btnDown:) forControlEvents:UIControlEventTouchDown];
    [b addTarget:self action:@selector(btnUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [self.view addSubview:b];
}

- (void)btnDown:(UIButton *)b {
    if (b.tag == 1) _moveFwd = YES; else if (b.tag == 2) _moveBack = YES;
    else if (b.tag == 3) _turnLeft = YES; else if (b.tag == 4) _turnRight = YES;
}
- (void)btnUp:(UIButton *)b {
    if (b.tag == 1) _moveFwd = NO; else if (b.tag == 2) _moveBack = NO;
    else if (b.tag == 3) _turnLeft = NO; else if (b.tag == 4) _turnRight = NO;
}

- (void)resetLevel {
    _px = 2.5; _py = 2.5; _dirX = 1.0; _dirY = 0.0; _planeX = 0.0; _planeY = 0.66;
    _hp = 100; _kills = 0; _flashTicks = 0;
    double pos[MAX_ENEMIES][2] = {{5.5,2.5},{8.5,4.5},{13.5,2.5},{12.5,8.5},{7.5,12.5},{13.5,14.5}};
    for (int i = 0; i < MAX_ENEMIES; i++) {
        _enemies[i].x = pos[i][0]; _enemies[i].y = pos[i][1]; _enemies[i].hp = 2; _enemies[i].alive = YES;
    }
}

- (void)fireWeapon {
    if (_hp <= 0) { [self resetLevel]; return; }
    _flashTicks = 5;
    // Hitscan check toward crosshair
    double bestDist = 999.0; int bestIdx = -1;
    for (int i = 0; i < MAX_ENEMIES; i++) {
        if (!_enemies[i].alive) continue;
        double dx = _enemies[i].x - _px, dy = _enemies[i].y - _py;
        double dist = hypot(dx, dy);
        double dot = (dx * _dirX + dy * _dirY) / fmax(dist, 0.001);
        if (dot > 0.96 && dist < bestDist && dist < 8.5) { bestDist = dist; bestIdx = i; }
    }
    if (bestIdx >= 0) {
        _enemies[bestIdx].hp--;
        if (_enemies[bestIdx].hp <= 0) { _enemies[bestIdx].alive = NO; _kills++; }
    }
}

static inline uint32_t PackRGBA(uint8_t r, uint8_t g, uint8_t b) {
    return (uint32_t)r | ((uint32_t)g << 8) | ((uint32_t)b << 16) | (0xFFu << 24);
}

- (void)step:(CADisplayLink *)link {
    if (_lastT == 0) { _lastT = link.timestamp; return; }
    double dt = fmin(0.05, link.timestamp - _lastT);
    _lastT = link.timestamp;

    double moveSpd = 3.2 * dt, rotSpd = 2.4 * dt;
    if (_moveFwd) {
        double nx = _px + _dirX * moveSpd, ny = _py + _dirY * moveSpd;
        if (kWorldMap[(int)_py][(int)nx] == 0) _px = nx;
        if (kWorldMap[(int)ny][(int)_px] == 0) _py = ny;
    }
    if (_moveBack) {
        double nx = _px - _dirX * moveSpd, ny = _py - _dirY * moveSpd;
        if (kWorldMap[(int)_py][(int)nx] == 0) _px = nx;
        if (kWorldMap[(int)ny][(int)_px] == 0) _py = ny;
    }
    if (_turnLeft || _turnRight) {
        double a = _turnLeft ? -rotSpd : rotSpd;
        double odx = _dirX, opx = _planeX;
        _dirX = _dirX * cos(a) - _dirY * sin(a);
        _dirY = odx * sin(a) + _dirY * cos(a);
        _planeX = _planeX * cos(a) - _planeY * sin(a);
        _planeY = opx * sin(a) + _planeY * cos(a);
    }

    // Move enemies slowly toward player
    for (int i = 0; i < MAX_ENEMIES; i++) {
        if (!_enemies[i].alive) continue;
        double dx = _px - _enemies[i].x, dy = _py - _enemies[i].y;
        double dist = hypot(dx, dy);
        if (dist > 0.8 && dist < 7.0) {
            double ex = _enemies[i].x + (dx/dist) * 0.75 * dt;
            double ey = _enemies[i].y + (dy/dist) * 0.75 * dt;
            if (kWorldMap[(int)_enemies[i].y][(int)ex] == 0) _enemies[i].x = ex;
            if (kWorldMap[(int)ey][(int)_enemies[i].x] == 0) _enemies[i].y = ey;
        }
    }

    // Ceiling & floor fill
    uint32_t ceilCol = PackRGBA(224, 245, 232);
    uint32_t floorCol = PackRGBA(28, 72, 46);
    for (int y = 0; y < FB_H / 2; y++)
        for (int x = 0; x < FB_W; x++) _fb[y * FB_W + x] = ceilCol;
    for (int y = FB_H / 2; y < FB_H; y++)
        for (int x = 0; x < FB_W; x++) _fb[y * FB_W + x] = floorCol;

    // DDA Raycasting
    for (int x = 0; x < FB_W; x++) {
        double camX = 2.0 * x / (double)FB_W - 1.0;
        double rdx = _dirX + _planeX * camX, rdy = _dirY + _planeY * camX;
        int mapX = (int)_px, mapY = (int)_py;
        double ddx = (rdx == 0) ? 1e30 : fabs(1.0 / rdx);
        double ddy = (rdy == 0) ? 1e30 : fabs(1.0 / rdy);
        int stepX, stepY, hit = 0, side = 0;
        double sdx, sdy;
        if (rdx < 0) { stepX = -1; sdx = (_px - mapX) * ddx; } else { stepX = 1; sdx = (mapX + 1.0 - _px) * ddx; }
        if (rdy < 0) { stepY = -1; sdy = (_py - mapY) * ddy; } else { stepY = 1; sdy = (mapY + 1.0 - _py) * ddy; }
        while (!hit) {
            if (sdx < sdy) { sdx += ddx; mapX += stepX; side = 0; }
            else { sdy += ddy; mapY += stepY; side = 1; }
            if (mapX < 0 || mapX >= MAP_W || mapY < 0 || mapY >= MAP_H) { hit = 1; break; }
            if (kWorldMap[mapY][mapX] > 0) hit = kWorldMap[mapY][mapX];
        }
        double dist = fmax(0.1, (side == 0) ? (sdx - ddx) : (sdy - ddy));
        _zbuf[x] = dist;
        int lineH = (int)(FB_H / dist);
        int drawStart = -lineH / 2 + FB_H / 2; if (drawStart < 0) drawStart = 0;
        int drawEnd = lineH / 2 + FB_H / 2; if (drawEnd >= FB_H) drawEnd = FB_H - 1;

        double shade = fmax(0.28, 1.0 - dist * 0.08) * (side ? 0.74 : 1.0);
        uint8_t cr = 34, cg = 165, cb = 96;
        if (hit == 2) { cr = 215; cg = 242; cb = 225; }
        else if (hit == 3) { cr = 22; cg = 115; cb = 68; }
        uint32_t col = PackRGBA((uint8_t)(cr * shade), (uint8_t)(cg * shade), (uint8_t)(cb * shade));
        for (int y = drawStart; y <= drawEnd; y++) _fb[y * FB_W + x] = col;
    }

    // Draw enemy sprites
    double invDet = 1.0 / (_planeX * _dirY - _dirX * _planeY);
    for (int i = 0; i < MAX_ENEMIES; i++) {
        if (!_enemies[i].alive) continue;
        double sx = _enemies[i].x - _px, sy = _enemies[i].y - _py;
        double tx = invDet * (_dirY * sx - _dirX * sy);
        double ty = invDet * (-_planeY * sx + _planeX * sy);
        if (ty <= 0.2) continue;
        int screenX = (int)((FB_W / 2.0) * (1.0 + tx / ty));
        int sprH = abs((int)(FB_H / ty));
        int sprW = sprH / 2;
        int y0 = MAX(0, -sprH/2 + FB_H/2), y1 = MIN(FB_H-1, sprH/2 + FB_H/2);
        int x0 = MAX(0, -sprW/2 + screenX), x1 = MIN(FB_W-1, sprW/2 + screenX);
        uint32_t ecol = (_enemies[i].hp > 1) ? PackRGBA(230, 58, 58) : PackRGBA(255, 168, 40);
        for (int x = x0; x <= x1; x++) {
            if (ty < _zbuf[x]) {
                for (int y = y0; y <= y1; y++) _fb[y * FB_W + x] = ecol;
            }
        }
    }

    // Crosshair & muzzle flash
    uint32_t ch = _flashTicks > 0 ? PackRGBA(255, 235, 60) : PackRGBA(255, 255, 255);
    if (_flashTicks > 0) _flashTicks--;
    for (int d = -4; d <= 4; d++) {
        _fb[(FB_H/2) * FB_W + (FB_W/2 + d)] = ch;
        _fb[(FB_H/2 + d) * FB_W + (FB_W/2)] = ch;
    }

    // Render framebuffer to CGImage
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef bctx = CGBitmapContextCreate(_fb, FB_W, FB_H, 8, FB_W * 4, cs,
                                              kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGImageRef cg = CGBitmapContextCreateImage(bctx);
    _screen.image = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg); CGContextRelease(bctx); CGColorSpaceRelease(cs);

    _hud.text = (_kills >= MAX_ENEMIES)
        ? @"RAYDOOM '95 · ВСЕ ВРАГИ УНИЧТОЖЕНЫ! 🏆"
        : [NSString stringWithFormat:@"RAYDOOM '95 · HP:%d  ВРАГИ:%d/%d", _hp, _kills, MAX_ENEMIES];
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[RayDoomVC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
