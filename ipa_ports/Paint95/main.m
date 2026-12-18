// Paint 95 — Retro 90s Canvas Sketchpad with Undo, Palette & Save to Photos (iOS 10.0+)
#import <UIKit/UIKit.h>

@interface PaintStroke : NSObject
@property (nonatomic, strong) UIBezierPath *path;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic, assign) CGFloat width;
@end
@implementation PaintStroke @end

@interface PaintCanvas : UIView
@property (nonatomic, strong) UIColor *brushColor;
@property (nonatomic, assign) CGFloat brushWidth;
- (void)undo;
- (void)clearAll;
- (UIImage *)renderImage;
@end

@implementation PaintCanvas {
    NSMutableArray<PaintStroke *> *_strokes;
    PaintStroke *_current;
}
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor whiteColor];
        _strokes = [NSMutableArray array];
        _brushColor = [UIColor colorWithRed:0.12 green:0.62 blue:0.35 alpha:1.0];
        _brushWidth = 5.0;
    }
    return self;
}
- (void)touchesBegan:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e {
    CGPoint p = [[t anyObject] locationInView:self];
    _current = [[PaintStroke alloc] init];
    _current.path = [UIBezierPath bezierPath];
    _current.path.lineCapStyle = kCGLineCapRound;
    _current.path.lineJoinStyle = kCGLineJoinRound;
    _current.color = self.brushColor;
    _current.width = self.brushWidth;
    [_current.path moveToPoint:p];
    [_current.path addLineToPoint:CGPointMake(p.x + 0.5, p.y + 0.5)];
    [_strokes addObject:_current];
    [self setNeedsDisplay];
}
- (void)touchesMoved:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e {
    CGPoint p = [[t anyObject] locationInView:self];
    [_current.path addLineToPoint:p];
    [self setNeedsDisplay];
}
- (void)undo { if (_strokes.count) { [_strokes removeLastObject]; [self setNeedsDisplay]; } }
- (void)clearAll { [_strokes removeAllObjects]; [self setNeedsDisplay]; }
- (void)drawRect:(CGRect)rect {
    for (PaintStroke *s in _strokes) {
        [s.color setStroke];
        s.path.lineWidth = s.width;
        [s.path stroke];
    }
}
- (UIImage *)renderImage {
    UIGraphicsBeginImageContextWithOptions(self.bounds.size, YES, [UIScreen mainScreen].scale);
    [self.layer renderInContext:UIGraphicsGetCurrentContext()];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}
@end

@interface PaintVC : UIViewController @end
@implementation PaintVC {
    PaintCanvas *_canvas;
    NSArray<UIColor *> *_palette;
    UILabel *_status;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(12, 24, 110, 30)];
    hdr.text = @"PAINT '95";
    hdr.font = [UIFont boldSystemFontOfSize:17];
    hdr.textColor = [UIColor colorWithRed:0.08 green:0.44 blue:0.24 alpha:1.0];
    [self.view addSubview:hdr];

    [self addTopBtn:@"UNDO" frame:CGRectMake(W - 196, 24, 58, 30) sel:@selector(doUndo)];
    [self addTopBtn:@"CLEAR" frame:CGRectMake(W - 132, 24, 58, 30) sel:@selector(doClear)];
    [self addTopBtn:@"SAVE" frame:CGRectMake(W - 68, 24, 58, 30) sel:@selector(doSave)];

    _canvas = [[PaintCanvas alloc] initWithFrame:CGRectMake(8, 62, W - 16, H - 156)];
    _canvas.layer.cornerRadius = 10;
    _canvas.clipsToBounds = YES;
    _canvas.layer.borderWidth = 2.0;
    _canvas.layer.borderColor = [UIColor colorWithRed:0.18 green:0.70 blue:0.42 alpha:0.85].CGColor;
    [self.view addSubview:_canvas];

    _palette = @[
        [UIColor colorWithRed:0.12 green:0.64 blue:0.36 alpha:1.0],
        [UIColor colorWithRed:0.06 green:0.20 blue:0.12 alpha:1.0],
        [UIColor colorWithRed:0.92 green:0.24 blue:0.26 alpha:1.0],
        [UIColor colorWithRed:0.18 green:0.50 blue:0.92 alpha:1.0],
        [UIColor colorWithRed:0.98 green:0.76 blue:0.14 alpha:1.0],
        [UIColor colorWithRed:0.62 green:0.32 blue:0.86 alpha:1.0],
        [UIColor colorWithRed:0.95 green:0.48 blue:0.16 alpha:1.0],
        [UIColor whiteColor]
    ];
    CGFloat bw = (W - 16 - 7 * 5) / 8.0;
    CGFloat py = CGRectGetMaxY(_canvas.frame) + 10;
    for (NSUInteger i = 0; i < _palette.count; i++) {
        UIButton *c = [UIButton buttonWithType:UIButtonTypeCustom];
        c.frame = CGRectMake(8 + i * (bw + 5), py, bw, 32);
        c.backgroundColor = _palette[i];
        c.layer.cornerRadius = 8;
        c.layer.borderWidth = 1.5;
        c.layer.borderColor = [UIColor colorWithRed:0.16 green:0.65 blue:0.38 alpha:0.6].CGColor;
        c.tag = (NSInteger)i;
        [c addTarget:self action:@selector(pickColor:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:c];
    }

    UISlider *sl = [[UISlider alloc] initWithFrame:CGRectMake(12, py + 40, W - 24, 30)];
    sl.minimumValue = 2.0; sl.maximumValue = 26.0; sl.value = 5.0;
    sl.minimumTrackTintColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0];
    [sl addTarget:self action:@selector(sizeChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:sl];
}
- (void)addTopBtn:(NSString *)t frame:(CGRect)f sel:(SEL)s {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = f; b.backgroundColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0];
    b.layer.cornerRadius = 8; [b setTitle:t forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [b addTarget:self action:s forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
}
- (void)pickColor:(UIButton *)b { _canvas.brushColor = _palette[(NSUInteger)b.tag]; }
- (void)sizeChanged:(UISlider *)s { _canvas.brushWidth = s.value; }
- (void)doUndo { [_canvas undo]; }
- (void)doClear { [_canvas clearAll]; }
- (void)doSave {
    UIImage *img = [_canvas renderImage];
    UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:@[img] applicationActivities:nil];
    [self presentViewController:av animated:YES completion:nil];
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[PaintVC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
