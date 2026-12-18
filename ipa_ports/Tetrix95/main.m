// Tetrix 95 — Complete 10x20 Tetris port for iPhone 5s / iOS 10.0+
#import <UIKit/UIKit.h>
#import <stdlib.h>

static const int kCols = 10;
static const int kRows = 20;

// 7 Tetrominoes, 4 rotations, 4 cells (x,y)
static const int kShapes[7][4][4][2] = {
    // I
    {{{0,1},{1,1},{2,1},{3,1}}, {{2,0},{2,1},{2,2},{2,3}}, {{0,2},{1,2},{2,2},{3,2}}, {{1,0},{1,1},{1,2},{1,3}}},
    // O
    {{{1,0},{2,0},{1,1},{2,1}}, {{1,0},{2,0},{1,1},{2,1}}, {{1,0},{2,0},{1,1},{2,1}}, {{1,0},{2,0},{1,1},{2,1}}},
    // T
    {{{1,0},{0,1},{1,1},{2,1}}, {{1,0},{1,1},{2,1},{1,2}}, {{0,1},{1,1},{2,1},{1,2}}, {{1,0},{0,1},{1,1},{1,2}}},
    // S
    {{{1,0},{2,0},{0,1},{1,1}}, {{1,0},{1,1},{2,1},{2,2}}, {{1,1},{2,1},{0,2},{1,2}}, {{0,0},{0,1},{1,1},{1,2}}},
    // Z
    {{{0,0},{1,0},{1,1},{2,1}}, {{2,0},{1,1},{2,1},{1,2}}, {{0,1},{1,1},{1,2},{2,2}}, {{1,0},{0,1},{1,1},{0,2}}},
    // J
    {{{0,0},{0,1},{1,1},{2,1}}, {{1,0},{2,0},{1,1},{1,2}}, {{0,1},{1,1},{2,1},{2,2}}, {{1,0},{1,1},{0,2},{1,2}}},
    // L
    {{{2,0},{0,1},{1,1},{2,1}}, {{1,0},{1,1},{1,2},{2,2}}, {{0,1},{1,1},{2,1},{0,2}}, {{0,0},{1,0},{1,1},{1,2}}}
};

@interface TetrixBoardView : UIView
@property (nonatomic, assign) int (*board)[kCols];
@property (nonatomic, assign) int curType, curRot, curX, curY, ghostY, nextType;
@property (nonatomic, assign) BOOL gameOver;
@end

@implementation TetrixBoardView

static UIColor *ColorForCell(int v) {
    switch (v) {
        case 1: return [UIColor colorWithRed:0.12 green:0.78 blue:0.75 alpha:1.0];
        case 2: return [UIColor colorWithRed:0.96 green:0.76 blue:0.16 alpha:1.0];
        case 3: return [UIColor colorWithRed:0.55 green:0.35 blue:0.86 alpha:1.0];
        case 4: return [UIColor colorWithRed:0.16 green:0.74 blue:0.42 alpha:1.0];
        case 5: return [UIColor colorWithRed:0.90 green:0.30 blue:0.34 alpha:1.0];
        case 6: return [UIColor colorWithRed:0.20 green:0.52 blue:0.92 alpha:1.0];
        case 7: return [UIColor colorWithRed:0.95 green:0.54 blue:0.18 alpha:1.0];
        default: return [UIColor clearColor];
    }
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat cw = floor(MIN(rect.size.width / kCols, rect.size.height / kRows));
    CGFloat bw = cw * kCols, bh = cw * kRows;
    CGFloat ox = floor((rect.size.width - bw) / 2.0);
    CGFloat oy = floor((rect.size.height - bh) / 2.0);

    [[UIColor colorWithRed:0.95 green:0.99 blue:0.96 alpha:1.0] setFill];
    CGContextFillRect(ctx, CGRectMake(ox, oy, bw, bh));

    // Grid
    [[UIColor colorWithRed:0.78 green:0.91 blue:0.82 alpha:0.65] setStroke];
    CGContextSetLineWidth(ctx, 0.7);
    for (int x = 0; x <= kCols; x++) {
        CGContextMoveToPoint(ctx, ox + x*cw, oy); CGContextAddLineToPoint(ctx, ox + x*cw, oy + bh);
    }
    for (int y = 0; y <= kRows; y++) {
        CGContextMoveToPoint(ctx, ox, oy + y*cw); CGContextAddLineToPoint(ctx, ox + bw, oy + y*cw);
    }
    CGContextStrokePath(ctx);

    // Locked blocks
    for (int r = 0; r < kRows; r++) {
        for (int c = 0; c < kCols; c++) {
            int v = self.board[r][c];
            if (v > 0) [self drawBlockInContext:ctx x:ox+c*cw y:oy+r*cw size:cw color:ColorForCell(v) alpha:1.0];
        }
    }

    if (!self.gameOver) {
        // Ghost
        for (int i = 0; i < 4; i++) {
            int gx = self.curX + kShapes[self.curType][self.curRot][i][0];
            int gy = self.ghostY + kShapes[self.curType][self.curRot][i][1];
            if (gy >= 0 && gy < kRows && gx >= 0 && gx < kCols) {
                [self drawBlockInContext:ctx x:ox+gx*cw y:oy+gy*cw size:cw color:ColorForCell(self.curType + 1) alpha:0.22];
            }
        }
        // Active piece
        for (int i = 0; i < 4; i++) {
            int px = self.curX + kShapes[self.curType][self.curRot][i][0];
            int py = self.curY + kShapes[self.curType][self.curRot][i][1];
            if (py >= 0 && py < kRows && px >= 0 && px < kCols) {
                [self drawBlockInContext:ctx x:ox+px*cw y:oy+py*cw size:cw color:ColorForCell(self.curType + 1) alpha:1.0];
            }
        }
    }

    [[UIColor colorWithRed:0.14 green:0.65 blue:0.37 alpha:1.0] setStroke];
    CGContextSetLineWidth(ctx, 2.5);
    CGContextStrokeRect(ctx, CGRectMake(ox, oy, bw, bh));
}

- (void)drawBlockInContext:(CGContextRef)ctx x:(CGFloat)x y:(CGFloat)y size:(CGFloat)s color:(UIColor *)c alpha:(CGFloat)a {
    CGRect r = CGRectMake(x + 1, y + 1, s - 2, s - 2);
    [[c colorWithAlphaComponent:a] setFill];
    UIBezierPath *bp = [UIBezierPath bezierPathWithRoundedRect:r cornerRadius:3.0];
    [bp fill];
    if (a > 0.5) {
        [[UIColor colorWithWhite:1.0 alpha:0.35] setFill];
        CGContextFillRect(ctx, CGRectMake(x + 3, y + 2, s - 6, 4));
    }
}

@end

@interface TetrixVC : UIViewController @end
@implementation TetrixVC {
    int _board[kRows][kCols];
    int _curType, _curRot, _curX, _curY, _nextType;
    NSInteger _score, _lines, _level, _best;
    BOOL _gameOver;
    NSTimer *_timer;
    UILabel *_hudLabel;
    TetrixBoardView *_boardView;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.91 green:0.98 blue:0.93 alpha:1.0];
    _best = [[NSUserDefaults standardUserDefaults] integerForKey:@"tetrix95_best"];

    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    _hudLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 22, W - 92, 34)];
    _hudLabel.font = [UIFont boldSystemFontOfSize:13.0];
    _hudLabel.textColor = [UIColor colorWithRed:0.06 green:0.34 blue:0.18 alpha:1.0];
    [self.view addSubview:_hudLabel];

    UIButton *rst = [UIButton buttonWithType:UIButtonTypeSystem];
    rst.frame = CGRectMake(W - 78, 24, 68, 30);
    rst.backgroundColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0];
    rst.layer.cornerRadius = 8;
    [rst setTitle:@"NEW" forState:UIControlStateNormal];
    [rst setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    rst.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [rst addTarget:self action:@selector(startNewGame) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:rst];

    _boardView = [[TetrixBoardView alloc] initWithFrame:CGRectMake(10, 60, W - 20, H - 156)];
    _boardView.backgroundColor = [UIColor clearColor];
    _boardView.board = _board;
    [self.view addSubview:_boardView];

    NSArray *labels = @[ @"◀", @"▶", @"↻", @"▼", @"DROP" ];
    CGFloat by = H - 84, bw = (W - 36) / 5.0;
    for (int i = 0; i < 5; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(8 + i * (bw + 5), by, bw, 58);
        b.backgroundColor = (i == 4) ? [UIColor colorWithRed:0.14 green:0.65 blue:0.37 alpha:1.0]
                                     : [UIColor colorWithWhite:1.0 alpha:0.92];
        b.layer.cornerRadius = 12;
        b.layer.borderWidth = 1.5;
        b.layer.borderColor = [UIColor colorWithRed:0.18 green:0.70 blue:0.42 alpha:0.7].CGColor;
        [b setTitle:labels[i] forState:UIControlStateNormal];
        [b setTitleColor:(i == 4 ? [UIColor whiteColor] : [UIColor colorWithRed:0.06 green:0.36 blue:0.19 alpha:1.0]) forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:(i == 4 ? 12 : 20)];
        b.tag = i;
        [b addTarget:self action:@selector(ctrlTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:b];
    }

    [self startNewGame];
}

- (void)startNewGame {
    memset(_board, 0, sizeof(_board));
    _score = 0; _lines = 0; _level = 1; _gameOver = NO;
    _nextType = arc4random_uniform(7);
    [self spawnPiece];
    [self resetTimer];
    [self syncView];
}

- (void)resetTimer {
    [_timer invalidate];
    NSTimeInterval iv = fmax(0.11, 0.56 - (_level - 1) * 0.045);
    _timer = [NSTimer scheduledTimerWithTimeInterval:iv target:self selector:@selector(tick) userInfo:nil repeats:YES];
}

- (BOOL)fitsType:(int)t rot:(int)rot x:(int)x y:(int)y {
    for (int i = 0; i < 4; i++) {
        int px = x + kShapes[t][rot][i][0];
        int py = y + kShapes[t][rot][i][1];
        if (px < 0 || px >= kCols || py >= kRows) return NO;
        if (py >= 0 && _board[py][px] != 0) return NO;
    }
    return YES;
}

- (void)spawnPiece {
    _curType = _nextType;
    _nextType = arc4random_uniform(7);
    _curRot = 0;
    _curX = 3;
    _curY = 0;
    if (![self fitsType:_curType rot:_curRot x:_curX y:_curY]) {
        _gameOver = YES;
        [_timer invalidate];
    }
}

- (void)lockPiece {
    for (int i = 0; i < 4; i++) {
        int px = _curX + kShapes[_curType][_curRot][i][0];
        int py = _curY + kShapes[_curType][_curRot][i][1];
        if (py >= 0 && py < kRows && px >= 0 && px < kCols) _board[py][px] = _curType + 1;
    }
    int cleared = 0;
    for (int r = kRows - 1; r >= 0; r--) {
        BOOL full = YES;
        for (int c = 0; c < kCols; c++) if (_board[r][c] == 0) { full = NO; break; }
        if (full) {
            cleared++;
            for (int rr = r; rr > 0; rr--) memcpy(_board[rr], _board[rr - 1], sizeof(_board[0]));
            memset(_board[0], 0, sizeof(_board[0]));
            r++;
        }
    }
    if (cleared > 0) {
        static const int pts[5] = {0, 100, 300, 500, 800};
        _score += pts[MIN(cleared, 4)] * _level;
        _lines += cleared;
        NSInteger newLvl = 1 + _lines / 10;
        if (newLvl != _level) { _level = newLvl; [self resetTimer]; }
        if (_score > _best) {
            _best = _score;
            [[NSUserDefaults standardUserDefaults] setInteger:_best forKey:@"tetrix95_best"];
        }
    }
    [self spawnPiece];
}

- (void)tick {
    if (_gameOver) return;
    if ([self fitsType:_curType rot:_curRot x:_curX y:_curY + 1]) _curY++;
    else [self lockPiece];
    [self syncView];
}

- (void)ctrlTapped:(UIButton *)b {
    if (_gameOver) { [self startNewGame]; return; }
    if (b.tag == 0 && [self fitsType:_curType rot:_curRot x:_curX - 1 y:_curY]) _curX--;
    else if (b.tag == 1 && [self fitsType:_curType rot:_curRot x:_curX + 1 y:_curY]) _curX++;
    else if (b.tag == 2) {
        int nr = (_curRot + 1) % 4;
        int kicks[3] = {0, -1, 1};
        for (int k = 0; k < 3; k++) {
            if ([self fitsType:_curType rot:nr x:_curX + kicks[k] y:_curY]) { _curRot = nr; _curX += kicks[k]; break; }
        }
    } else if (b.tag == 3) {
        if ([self fitsType:_curType rot:_curRot x:_curX y:_curY + 1]) { _curY++; _score++; }
        else [self lockPiece];
    } else if (b.tag == 4) {
        while ([self fitsType:_curType rot:_curRot x:_curX y:_curY + 1]) { _curY++; _score += 2; }
        [self lockPiece];
    }
    [self syncView];
}

- (void)syncView {
    int gy = _curY;
    while ([self fitsType:_curType rot:_curRot x:_curX y:gy + 1]) gy++;
    _boardView.curType = _curType; _boardView.curRot = _curRot;
    _boardView.curX = _curX; _boardView.curY = _curY; _boardView.ghostY = gy;
    _boardView.nextType = _nextType; _boardView.gameOver = _gameOver;
    [_boardView setNeedsDisplay];
    _hudLabel.text = _gameOver
        ? [NSString stringWithFormat:@"GAME OVER · %ld (Рекорд %ld)", (long)_score, (long)_best]
        : [NSString stringWithFormat:@"Счёт: %ld  Ур:%ld  Рекорд:%ld", (long)_score, (long)_level, (long)_best];
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[TetrixVC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
