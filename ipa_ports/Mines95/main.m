// Mines 95 — Authentic Windows 95 Minesweeper (Сапёр) for iOS 10.0+
#import <UIKit/UIKit.h>
#import <stdlib.h>

@interface Mines95VC : UIViewController @end
@implementation Mines95VC {
    int _rows, _cols, _mines;
    int _val[20][14];    // -1 = mine, 0..8 = adjacent count
    int _state[20][14];  // 0=hidden, 1=open, 2=flagged
    BOOL _placed, _over, _won, _flagMode;
    NSInteger _seconds;
    NSTimer *_timer;
    UILabel *_minesLbl, *_timeLbl;
    UIButton *_faceBtn, *_flagBtn;
    UIView *_gridView;
    NSMutableArray<UIButton *> *_btns;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
    _btns = [NSMutableArray array];

    CGFloat W = self.view.bounds.size.width;
    _minesLbl = [self makeCounter:CGRectMake(12, 26, 78, 36)];
    _timeLbl = [self makeCounter:CGRectMake(W - 90, 26, 78, 36)];

    _faceBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _faceBtn.frame = CGRectMake((W - 44)/2, 24, 44, 40);
    _faceBtn.backgroundColor = [UIColor whiteColor];
    _faceBtn.layer.cornerRadius = 10;
    _faceBtn.layer.borderWidth = 1.5;
    _faceBtn.layer.borderColor = [UIColor colorWithRed:0.18 green:0.70 blue:0.42 alpha:1.0].CGColor;
    _faceBtn.titleLabel.font = [UIFont systemFontOfSize:24];
    [_faceBtn addTarget:self action:@selector(restart) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_faceBtn];

    NSArray *diffs = @[ @"9×9", @"11×14", @"13×18" ];
    for (int i = 0; i < 3; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(12 + i * 70, 74, 64, 30);
        b.backgroundColor = [UIColor whiteColor];
        b.layer.cornerRadius = 8;
        b.layer.borderWidth = 1.2;
        b.layer.borderColor = [UIColor colorWithRed:0.20 green:0.70 blue:0.42 alpha:0.8].CGColor;
        [b setTitle:diffs[i] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor colorWithRed:0.08 green:0.42 blue:0.22 alpha:1.0] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
        b.tag = i;
        [b addTarget:self action:@selector(pickDiff:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:b];
    }

    _flagBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _flagBtn.frame = CGRectMake(W - 96, 74, 84, 30);
    _flagBtn.layer.cornerRadius = 8;
    _flagBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [_flagBtn addTarget:self action:@selector(toggleFlag) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_flagBtn];

    _gridView = [[UIView alloc] initWithFrame:CGRectMake(8, 114, W - 16, self.view.bounds.size.height - 126)];
    [self.view addSubview:_gridView];

    _rows = 9; _cols = 9; _mines = 10;
    [self updateFlagBtn];
    [self restart];
}

- (UILabel *)makeCounter:(CGRect)f {
    UILabel *l = [[UILabel alloc] initWithFrame:f];
    l.backgroundColor = [UIColor colorWithRed:0.07 green:0.28 blue:0.16 alpha:1.0];
    l.textColor = [UIColor colorWithRed:0.45 green:1.0 blue:0.65 alpha:1.0];
    l.font = [UIFont fontWithName:@"Menlo-Bold" size:18] ?: [UIFont boldSystemFontOfSize:18];
    l.textAlignment = NSTextAlignmentCenter;
    l.layer.cornerRadius = 8;
    l.clipsToBounds = YES;
    [self.view addSubview:l];
    return l;
}

- (void)pickDiff:(UIButton *)b {
    if (b.tag == 0) { _cols = 9; _rows = 9; _mines = 10; }
    else if (b.tag == 1) { _cols = 11; _rows = 14; _mines = 24; }
    else { _cols = 13; _rows = 18; _mines = 42; }
    [self restart];
}

- (void)toggleFlag {
    _flagMode = !_flagMode;
    [self updateFlagBtn];
}

- (void)updateFlagBtn {
    _flagBtn.backgroundColor = _flagMode ? [UIColor colorWithRed:0.16 green:0.70 blue:0.40 alpha:1.0] : [UIColor whiteColor];
    [_flagBtn setTitle:_flagMode ? @"🚩 ФЛАГ: ON" : @"⛏ ОТКРЫТЬ" forState:UIControlStateNormal];
    [_flagBtn setTitleColor:(_flagMode ? [UIColor whiteColor] : [UIColor colorWithRed:0.08 green:0.40 blue:0.22 alpha:1.0]) forState:UIControlStateNormal];
    _flagBtn.layer.borderWidth = 1.2;
    _flagBtn.layer.borderColor = [UIColor colorWithRed:0.16 green:0.70 blue:0.40 alpha:1.0].CGColor;
}

- (void)restart {
    [_timer invalidate]; _timer = nil;
    memset(_val, 0, sizeof(_val));
    memset(_state, 0, sizeof(_state));
    _placed = NO; _over = NO; _won = NO; _seconds = 0;
    for (UIView *v in _btns) [v removeFromSuperview];
    [_btns removeAllObjects];

    CGFloat gw = _gridView.bounds.size.width, gh = _gridView.bounds.size.height;
    CGFloat cs = floor(MIN(gw / _cols, gh / _rows));
    CGFloat ox = floor((gw - cs * _cols) / 2.0), oy = floor((gh - cs * _rows) / 2.0);
    for (int r = 0; r < _rows; r++) {
        for (int c = 0; c < _cols; c++) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.frame = CGRectMake(ox + c*cs + 1, oy + r*cs + 1, cs - 2, cs - 2);
            b.tag = r * 100 + c;
            b.layer.cornerRadius = 4;
            b.titleLabel.font = [UIFont boldSystemFontOfSize:MAX(11, cs * 0.52)];
            [b addTarget:self action:@selector(cellTapped:) forControlEvents:UIControlEventTouchUpInside];
            [_gridView addSubview:b];
            [_btns addObject:b];
        }
    }
    [self refreshAll];
}

- (void)placeMinesAvoidingR:(int)sr c:(int)sc {
    int placed = 0;
    while (placed < _mines) {
        int r = arc4random_uniform((uint32_t)_rows), c = arc4random_uniform((uint32_t)_cols);
        if (_val[r][c] == -1) continue;
        if (abs(r - sr) <= 1 && abs(c - sc) <= 1) continue;
        _val[r][c] = -1; placed++;
    }
    for (int r = 0; r < _rows; r++) {
        for (int c = 0; c < _cols; c++) {
            if (_val[r][c] == -1) continue;
            int cnt = 0;
            for (int dr=-1; dr<=1; dr++) for (int dc=-1; dc<=1; dc++) {
                int nr=r+dr, nc=c+dc;
                if (nr>=0 && nr<_rows && nc>=0 && nc<_cols && _val[nr][nc]==-1) cnt++;
            }
            _val[r][c] = cnt;
        }
    }
    _placed = YES;
    _timer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(tickSec) userInfo:nil repeats:YES];
}

- (void)tickSec { _seconds++; _timeLbl.text = [NSString stringWithFormat:@"%03ld", (long)MIN(_seconds, 999)]; }

- (void)revealR:(int)r c:(int)c {
    if (r < 0 || r >= _rows || c < 0 || c >= _cols || _state[r][c] != 0) return;
    _state[r][c] = 1;
    if (_val[r][c] == 0) {
        for (int dr=-1; dr<=1; dr++) for (int dc=-1; dc<=1; dc++) [self revealR:r+dr c:c+dc];
    }
}

- (void)cellTapped:(UIButton *)b {
    if (_over) return;
    int r = (int)(b.tag / 100), c = (int)(b.tag % 100);
    if (_flagMode) {
        if (_state[r][c] == 0) _state[r][c] = 2;
        else if (_state[r][c] == 2) _state[r][c] = 0;
        [self refreshAll];
        return;
    }
    if (_state[r][c] != 0) return;
    if (!_placed) [self placeMinesAvoidingR:r c:c];
    if (_val[r][c] == -1) {
        _over = YES; _won = NO; [_timer invalidate];
        for (int rr=0; rr<_rows; rr++) for (int cc=0; cc<_cols; cc++) if (_val[rr][cc]==-1) _state[rr][cc]=1;
    } else {
        [self revealR:r c:c];
        int hiddenSafe = 0;
        for (int rr=0; rr<_rows; rr++) for (int cc=0; cc<_cols; cc++) if (_val[rr][cc]!=-1 && _state[rr][cc]!=1) hiddenSafe++;
        if (hiddenSafe == 0) { _over = YES; _won = YES; [_timer invalidate]; }
    }
    [self refreshAll];
}

- (void)refreshAll {
    int flags = 0;
    for (int r=0; r<_rows; r++) for (int c=0; c<_cols; c++) if (_state[r][c]==2) flags++;
    _minesLbl.text = [NSString stringWithFormat:@"%03d", MAX(0, _mines - flags)];
    _timeLbl.text = [NSString stringWithFormat:@"%03ld", (long)MIN(_seconds, 999)];
    [_faceBtn setTitle:(_over ? (_won ? @"😎" : @"😵") : @"🙂") forState:UIControlStateNormal];

    NSArray<UIColor *> *numColors = @[
        [UIColor clearColor],
        [UIColor colorWithRed:0.10 green:0.42 blue:0.86 alpha:1.0],
        [UIColor colorWithRed:0.10 green:0.56 blue:0.28 alpha:1.0],
        [UIColor colorWithRed:0.86 green:0.18 blue:0.22 alpha:1.0],
        [UIColor colorWithRed:0.35 green:0.15 blue:0.70 alpha:1.0],
        [UIColor colorWithRed:0.65 green:0.12 blue:0.12 alpha:1.0],
        [UIColor colorWithRed:0.08 green:0.55 blue:0.55 alpha:1.0],
        [UIColor blackColor], [UIColor darkGrayColor]
    ];

    NSUInteger idx = 0;
    for (int r = 0; r < _rows; r++) {
        for (int c = 0; c < _cols; c++) {
            UIButton *b = _btns[idx++];
            int st = _state[r][c];
            if (st == 0) {
                b.backgroundColor = [UIColor colorWithRed:0.76 green:0.93 blue:0.82 alpha:1.0];
                b.layer.borderWidth = 1.0;
                b.layer.borderColor = [UIColor colorWithRed:0.32 green:0.74 blue:0.48 alpha:0.7].CGColor;
                [b setTitle:@"" forState:UIControlStateNormal];
            } else if (st == 2) {
                b.backgroundColor = [UIColor colorWithRed:0.84 green:0.96 blue:0.88 alpha:1.0];
                b.layer.borderWidth = 1.0;
                b.layer.borderColor = [UIColor colorWithRed:0.18 green:0.70 blue:0.42 alpha:1.0].CGColor;
                [b setTitle:@"🚩" forState:UIControlStateNormal];
            } else {
                b.backgroundColor = [UIColor whiteColor];
                b.layer.borderWidth = 0.6;
                b.layer.borderColor = [UIColor colorWithRed:0.82 green:0.92 blue:0.85 alpha:1.0].CGColor;
                int v = _val[r][c];
                if (v == -1) {
                    b.backgroundColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.82 alpha:1.0];
                    [b setTitle:@"💣" forState:UIControlStateNormal];
                } else if (v > 0) {
                    [b setTitle:[NSString stringWithFormat:@"%d", v] forState:UIControlStateNormal];
                    [b setTitleColor:numColors[(NSUInteger)v] forState:UIControlStateNormal];
                } else {
                    [b setTitle:@"" forState:UIControlStateNormal];
                }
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
    self.window.rootViewController = [[Mines95VC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
