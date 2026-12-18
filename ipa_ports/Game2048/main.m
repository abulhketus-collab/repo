// 2048 Mint — Native iOS 10.0+ 2048 Puzzle with Undo & Best Score
#import <UIKit/UIKit.h>
#import <stdlib.h>

@interface Game2048VC : UIViewController @end
@implementation Game2048VC {
    int _grid[4][4], _prev[4][4];
    NSInteger _score, _prevScore, _best;
    BOOL _canUndo;
    UILabel *_scoreLbl, *_bestLbl;
    UIView *_board;
    UILabel *_cells[4][4];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
    _best = [[NSUserDefaults standardUserDefaults] integerForKey:@"g2048_best"];

    CGFloat W = self.view.bounds.size.width;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(14, 28, 130, 38)];
    title.text = @"2048 MINT";
    title.font = [UIFont boldSystemFontOfSize:24];
    title.textColor = [UIColor colorWithRed:0.08 green:0.45 blue:0.24 alpha:1.0];
    [self.view addSubview:title];

    _scoreLbl = [self makeStatBox:CGRectMake(W - 166, 26, 74, 42)];
    _bestLbl = [self makeStatBox:CGRectMake(W - 86, 26, 74, 42)];

    UIButton *undoBtn = [self makeBtn:@"UNDO" frame:CGRectMake(14, 78, 84, 34) sel:@selector(undoMove)];
    UIButton *newBtn = [self makeBtn:@"НОВАЯ ИГРА" frame:CGRectMake(W - 126, 78, 112, 34) sel:@selector(newGame)];
    (void)undoBtn; (void)newBtn;

    CGFloat bSize = MIN(W - 24, 340);
    _board = [[UIView alloc] initWithFrame:CGRectMake((W - bSize)/2, 132, bSize, bSize)];
    _board.backgroundColor = [UIColor colorWithRed:0.75 green:0.90 blue:0.80 alpha:1.0];
    _board.layer.cornerRadius = 14;
    [self.view addSubview:_board];

    CGFloat gap = 8, cs = (bSize - gap * 5) / 4.0;
    for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 4; c++) {
            UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(gap + c*(cs+gap), gap + r*(cs+gap), cs, cs)];
            l.textAlignment = NSTextAlignmentCenter;
            l.layer.cornerRadius = 10;
            l.clipsToBounds = YES;
            l.adjustsFontSizeToFitWidth = YES;
            [_board addSubview:l];
            _cells[r][c] = l;
        }
    }

    UISwipeGestureRecognizerDirection dirs[4] = {
        UISwipeGestureRecognizerDirectionLeft, UISwipeGestureRecognizerDirectionRight,
        UISwipeGestureRecognizerDirectionUp, UISwipeGestureRecognizerDirectionDown
    };
    for (int i = 0; i < 4; i++) {
        UISwipeGestureRecognizer *sw = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(handleSwipe:)];
        sw.direction = dirs[i];
        [self.view addGestureRecognizer:sw];
    }

    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(14, CGRectGetMaxY(_board.frame) + 18, W - 28, 36)];
    hint.text = @"Свайпайте в любую сторону, чтобы объединять плитки до 2048!";
    hint.textAlignment = NSTextAlignmentCenter;
    hint.numberOfLines = 2;
    hint.font = [UIFont systemFontOfSize:13];
    hint.textColor = [UIColor colorWithRed:0.24 green:0.50 blue:0.35 alpha:1.0];
    [self.view addSubview:hint];

    [self newGame];
}

- (UILabel *)makeStatBox:(CGRect)f {
    UILabel *l = [[UILabel alloc] initWithFrame:f];
    l.backgroundColor = [UIColor whiteColor];
    l.layer.cornerRadius = 10;
    l.clipsToBounds = YES;
    l.layer.borderWidth = 1.2;
    l.layer.borderColor = [UIColor colorWithRed:0.55 green:0.85 blue:0.66 alpha:1.0].CGColor;
    l.numberOfLines = 2;
    l.textAlignment = NSTextAlignmentCenter;
    l.font = [UIFont boldSystemFontOfSize:11];
    l.textColor = [UIColor colorWithRed:0.08 green:0.42 blue:0.22 alpha:1.0];
    [self.view addSubview:l];
    return l;
}

- (UIButton *)makeBtn:(NSString *)t frame:(CGRect)f sel:(SEL)s {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = f;
    b.backgroundColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.39 alpha:1.0];
    b.layer.cornerRadius = 9;
    [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [b addTarget:self action:s forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
    return b;
}

- (void)newGame {
    memset(_grid, 0, sizeof(_grid));
    _score = 0; _canUndo = NO;
    [self spawnTile]; [self spawnTile];
    [self refreshUI];
}

- (void)undoMove {
    if (!_canUndo) return;
    memcpy(_grid, _prev, sizeof(_grid));
    _score = _prevScore; _canUndo = NO;
    [self refreshUI];
}

- (void)spawnTile {
    int empty[16][2], n = 0;
    for (int r = 0; r < 4; r++) for (int c = 0; c < 4; c++) if (_grid[r][c] == 0) { empty[n][0]=r; empty[n][1]=c; n++; }
    if (n == 0) return;
    int pick = arc4random_uniform((uint32_t)n);
    _grid[empty[pick][0]][empty[pick][1]] = (arc4random_uniform(10) == 0) ? 4 : 2;
}

- (BOOL)slideLine:(int *)line {
    int tmp[4] = {0}, p = 0;
    BOOL moved = NO;
    for (int i = 0; i < 4; i++) if (line[i] != 0) tmp[p++] = line[i];
    for (int i = 0; i < 3; i++) {
        if (tmp[i] != 0 && tmp[i] == tmp[i+1]) {
            tmp[i] *= 2; _score += tmp[i]; tmp[i+1] = 0;
        }
    }
    int res[4] = {0}; p = 0;
    for (int i = 0; i < 4; i++) if (tmp[i] != 0) res[p++] = tmp[i];
    for (int i = 0; i < 4; i++) { if (line[i] != res[i]) moved = YES; line[i] = res[i]; }
    return moved;
}

- (void)handleSwipe:(UISwipeGestureRecognizer *)sw {
    int backup[4][4]; memcpy(backup, _grid, sizeof(_grid));
    NSInteger oldScore = _score;
    BOOL moved = NO;
    for (int i = 0; i < 4; i++) {
        int line[4];
        for (int j = 0; j < 4; j++) {
            if (sw.direction == UISwipeGestureRecognizerDirectionLeft) line[j] = _grid[i][j];
            else if (sw.direction == UISwipeGestureRecognizerDirectionRight) line[j] = _grid[i][3-j];
            else if (sw.direction == UISwipeGestureRecognizerDirectionUp) line[j] = _grid[j][i];
            else line[j] = _grid[3-j][i];
        }
        if ([self slideLine:line]) moved = YES;
        for (int j = 0; j < 4; j++) {
            if (sw.direction == UISwipeGestureRecognizerDirectionLeft) _grid[i][j] = line[j];
            else if (sw.direction == UISwipeGestureRecognizerDirectionRight) _grid[i][3-j] = line[j];
            else if (sw.direction == UISwipeGestureRecognizerDirectionUp) _grid[j][i] = line[j];
            else _grid[3-j][i] = line[j];
        }
    }
    if (moved) {
        memcpy(_prev, backup, sizeof(_prev)); _prevScore = oldScore; _canUndo = YES;
        if (_score > _best) {
            _best = _score;
            [[NSUserDefaults standardUserDefaults] setInteger:_best forKey:@"g2048_best"];
        }
        [self spawnTile];
        [self refreshUI];
    }
}

- (void)refreshUI {
    _scoreLbl.text = [NSString stringWithFormat:@"СЧЁТ\n%ld", (long)_score];
    _bestLbl.text = [NSString stringWithFormat:@"РЕКОРД\n%ld", (long)_best];
    for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 4; c++) {
            int v = _grid[r][c];
            UILabel *l = _cells[r][c];
            l.text = v ? [NSString stringWithFormat:@"%d", v] : @"";
            l.font = [UIFont boldSystemFontOfSize:(v >= 1024 ? 19 : (v >= 128 ? 22 : 26))];
            switch (v) {
                case 0: l.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.60]; break;
                case 2: l.backgroundColor = [UIColor colorWithRed:0.96 green:1.0 blue:0.97 alpha:1.0]; l.textColor = [UIColor colorWithRed:0.08 green:0.42 blue:0.22 alpha:1.0]; break;
                case 4: l.backgroundColor = [UIColor colorWithRed:0.84 green:0.97 blue:0.89 alpha:1.0]; l.textColor = [UIColor colorWithRed:0.06 green:0.38 blue:0.20 alpha:1.0]; break;
                case 8: l.backgroundColor = [UIColor colorWithRed:0.56 green:0.90 blue:0.69 alpha:1.0]; l.textColor = [UIColor whiteColor]; break;
                case 16: l.backgroundColor = [UIColor colorWithRed:0.30 green:0.82 blue:0.52 alpha:1.0]; l.textColor = [UIColor whiteColor]; break;
                case 32: l.backgroundColor = [UIColor colorWithRed:0.16 green:0.72 blue:0.41 alpha:1.0]; l.textColor = [UIColor whiteColor]; break;
                case 64: l.backgroundColor = [UIColor colorWithRed:0.10 green:0.60 blue:0.34 alpha:1.0]; l.textColor = [UIColor whiteColor]; break;
                case 128: l.backgroundColor = [UIColor colorWithRed:0.12 green:0.66 blue:0.62 alpha:1.0]; l.textColor = [UIColor whiteColor]; break;
                case 256: l.backgroundColor = [UIColor colorWithRed:0.16 green:0.56 blue:0.82 alpha:1.0]; l.textColor = [UIColor whiteColor]; break;
                case 512: l.backgroundColor = [UIColor colorWithRed:0.45 green:0.42 blue:0.86 alpha:1.0]; l.textColor = [UIColor whiteColor]; break;
                case 1024: l.backgroundColor = [UIColor colorWithRed:0.88 green:0.56 blue:0.18 alpha:1.0]; l.textColor = [UIColor whiteColor]; break;
                default: l.backgroundColor = [UIColor colorWithRed:0.96 green:0.74 blue:0.12 alpha:1.0]; l.textColor = [UIColor whiteColor]; break;
            }
        }
    }
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[Game2048VC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
