// Calc95 — Retro White-Mint Scientific Calculator for iOS 10.0-12.5
#import <UIKit/UIKit.h>
#import <math.h>

@interface Calc95VC : UIViewController @end
@implementation Calc95VC {
    UILabel *_exprLbl;
    UILabel *_valLbl;
    double _acc;
    NSString *_op;
    BOOL _reset;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.93 green:0.99 blue:0.95 alpha:1.0];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    UIView *disp = [[UIView alloc] initWithFrame:CGRectMake(10, 26, W - 20, 108)];
    disp.backgroundColor = [UIColor whiteColor];
    disp.layer.cornerRadius = 14;
    disp.layer.borderWidth = 1.5;
    disp.layer.borderColor = [UIColor colorWithRed:0.46 green:0.82 blue:0.62 alpha:1.0].CGColor;
    [self.view addSubview:disp];

    _exprLbl = [[UILabel alloc] initWithFrame:CGRectMake(12, 8, W - 44, 24)];
    _exprLbl.textAlignment = NSTextAlignmentRight;
    _exprLbl.font = [UIFont fontWithName:@"Menlo" size:13] ?: [UIFont systemFontOfSize:13];
    _exprLbl.textColor = [UIColor colorWithRed:0.25 green:0.55 blue:0.38 alpha:1.0];
    _exprLbl.text = @"SciCalc '95";
    [disp addSubview:_exprLbl];

    _valLbl = [[UILabel alloc] initWithFrame:CGRectMake(12, 38, W - 44, 62)];
    _valLbl.textAlignment = NSTextAlignmentRight;
    _valLbl.font = [UIFont boldSystemFontOfSize:34];
    _valLbl.adjustsFontSizeToFitWidth = YES;
    _valLbl.textColor = [UIColor colorWithRed:0.06 green:0.24 blue:0.14 alpha:1.0];
    _valLbl.text = @"0";
    [disp addSubview:_valLbl];

    NSArray<NSArray<NSString *> *> *rows = @[
        @[ @"sin", @"cos", @"tan", @"√" ],
        @[ @"ln", @"log", @"x²", @"π" ],
        @[ @"C", @"±", @"%", @"÷" ],
        @[ @"7", @"8", @"9", @"×" ],
        @[ @"4", @"5", @"6", @"−" ],
        @[ @"1", @"2", @"3", @"+" ],
        @[ @"0", @".", @"⌫", @"=" ]
    ];
    CGFloat topY = 146;
    CGFloat availH = H - topY - 14;
    CGFloat rh = availH / rows.count;
    CGFloat cw = (W - 20) / 4.0;
    for (NSUInteger r = 0; r < rows.count; r++) {
        for (NSUInteger c = 0; c < 4; c++) {
            NSString *k = rows[r][c];
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            b.frame = CGRectMake(10 + c * cw + 3, topY + r * rh + 3, cw - 6, rh - 6);
            b.layer.cornerRadius = 11;
            b.layer.borderWidth = 1.0;
            BOOL isOp = ([k isEqualToString:@"+"] || [k isEqualToString:@"−"] || [k isEqualToString:@"×"] || [k isEqualToString:@"÷"] || [k isEqualToString:@"="]);
            BOOL isSci = (r < 2);
            if (isOp) {
                b.backgroundColor = [UIColor colorWithRed:0.14 green:0.68 blue:0.38 alpha:1.0];
                b.layer.borderColor = [UIColor colorWithRed:0.08 green:0.46 blue:0.24 alpha:1.0].CGColor;
                [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            } else if (isSci) {
                b.backgroundColor = [UIColor colorWithRed:0.86 green:0.97 blue:0.90 alpha:1.0];
                b.layer.borderColor = [UIColor colorWithRed:0.56 green:0.84 blue:0.68 alpha:1.0].CGColor;
                [b setTitleColor:[UIColor colorWithRed:0.08 green:0.42 blue:0.24 alpha:1.0] forState:UIControlStateNormal];
            } else {
                b.backgroundColor = [UIColor whiteColor];
                b.layer.borderColor = [UIColor colorWithRed:0.72 green:0.90 blue:0.78 alpha:1.0].CGColor;
                [b setTitleColor:[UIColor colorWithRed:0.07 green:0.22 blue:0.14 alpha:1.0] forState:UIControlStateNormal];
            }
            [b setTitle:k forState:UIControlStateNormal];
            b.titleLabel.font = [UIFont boldSystemFontOfSize:(isSci ? 15 : 20)];
            [b addTarget:self action:@selector(keyTap:) forControlEvents:UIControlEventTouchUpInside];
            [self.view addSubview:b];
        }
    }
}
- (void)setNum:(double)v {
    if (isnan(v) || isinf(v)) { _valLbl.text = @"Ошибка"; _reset = YES; return; }
    _valLbl.text = [NSString stringWithFormat:@"%.10g", v];
}
- (void)keyTap:(UIButton *)b {
    NSString *k = b.currentTitle;
    double cur = [_valLbl.text doubleValue];
    if ([k isEqualToString:@"C"]) { _acc = 0; _op = nil; _reset = NO; _valLbl.text = @"0"; _exprLbl.text = @""; return; }
    if ([k isEqualToString:@"⌫"]) {
        if (_valLbl.text.length > 1) _valLbl.text = [_valLbl.text substringToIndex:_valLbl.text.length - 1];
        else _valLbl.text = @"0";
        return;
    }
    if ([k isEqualToString:@"±"]) { [self setNum:-cur]; return; }
    if ([k isEqualToString:@"%"]) { [self setNum:cur / 100.0]; return; }
    if ([k isEqualToString:@"π"]) { [self setNum:M_PI]; _reset = YES; return; }
    if ([k isEqualToString:@"sin"]) { _exprLbl.text = [NSString stringWithFormat:@"sin(%g)", cur]; [self setNum:sin(cur * M_PI / 180.0)]; _reset = YES; return; }
    if ([k isEqualToString:@"cos"]) { _exprLbl.text = [NSString stringWithFormat:@"cos(%g)", cur]; [self setNum:cos(cur * M_PI / 180.0)]; _reset = YES; return; }
    if ([k isEqualToString:@"tan"]) { _exprLbl.text = [NSString stringWithFormat:@"tan(%g)", cur]; [self setNum:tan(cur * M_PI / 180.0)]; _reset = YES; return; }
    if ([k isEqualToString:@"√"]) { _exprLbl.text = [NSString stringWithFormat:@"√(%g)", cur]; [self setNum:sqrt(cur)]; _reset = YES; return; }
    if ([k isEqualToString:@"x²"]) { _exprLbl.text = [NSString stringWithFormat:@"(%g)²", cur]; [self setNum:cur * cur]; _reset = YES; return; }
    if ([k isEqualToString:@"ln"]) { _exprLbl.text = [NSString stringWithFormat:@"ln(%g)", cur]; [self setNum:log(cur)]; _reset = YES; return; }
    if ([k isEqualToString:@"log"]) { _exprLbl.text = [NSString stringWithFormat:@"log(%g)", cur]; [self setNum:log10(cur)]; _reset = YES; return; }
    if ([k isEqualToString:@"+"] || [k isEqualToString:@"−"] || [k isEqualToString:@"×"] || [k isEqualToString:@"÷"]) {
        _acc = cur; _op = k; _reset = YES;
        _exprLbl.text = [NSString stringWithFormat:@"%.10g %@", _acc, _op];
        return;
    }
    if ([k isEqualToString:@"="]) {
        if (!_op) return;
        double res = cur;
        if ([_op isEqualToString:@"+"]) res = _acc + cur;
        else if ([_op isEqualToString:@"−"]) res = _acc - cur;
        else if ([_op isEqualToString:@"×"]) res = _acc * cur;
        else if ([_op isEqualToString:@"÷"]) res = (cur != 0) ? (_acc / cur) : NAN;
        _exprLbl.text = [NSString stringWithFormat:@"%.10g %@ %.10g =", _acc, _op, cur];
        [self setNum:res];
        _op = nil; _reset = YES;
        return;
    }
    if (_reset || [_valLbl.text isEqualToString:@"0"]) {
        _valLbl.text = [k isEqualToString:@"."] ? @"0." : k;
        _reset = NO;
    } else {
        if ([k isEqualToString:@"."] && [_valLbl.text rangeOfString:@"."].location != NSNotFound) return;
        _valLbl.text = [_valLbl.text stringByAppendingString:k];
    }
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [Calc95VC new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class])); } }
