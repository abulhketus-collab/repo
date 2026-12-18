// Weather 95 — Live Open-Meteo Weather Port for iOS 10.0-12.5 (replaces dead stock Weather!)
#import <UIKit/UIKit.h>

@interface WTLS : NSObject <NSURLSessionDelegate>
+ (instancetype)shared;
+ (NSURLSession *)session;
@end
@implementation WTLS
+ (instancetype)shared { static WTLS *s; static dispatch_once_t o; dispatch_once(&o, ^{ s = [self new]; }); return s; }
+ (NSURLSession *)session {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
    c.timeoutIntervalForRequest = 15;
    return [NSURLSession sessionWithConfiguration:c delegate:[self shared] delegateQueue:nil];
}
- (void)URLSession:(NSURLSession *)s didReceiveChallenge:(NSURLAuthenticationChallenge *)ch
 completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))cb {
    if ([ch.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust] && ch.protectionSpace.serverTrust) {
        cb(NSURLSessionAuthChallengeUseCredential, [NSURLCredential credentialForTrust:ch.protectionSpace.serverTrust]); return;
    }
    cb(NSURLSessionAuthChallengePerformDefaultHandling, nil);
}
@end

@interface Weather95VC : UIViewController <UITextFieldDelegate> @end
@implementation Weather95VC {
    UITextField *_cityField;
    UILabel *_cityLbl, *_tempLbl, *_condLbl;
    UITextView *_forecastView;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(12, 24, W - 24, 28)];
    hdr.text = @"☀ WEATHER '95 (Open-Meteo)";
    hdr.font = [UIFont boldSystemFontOfSize:15.5];
    hdr.textColor = [UIColor colorWithRed:0.07 green:0.42 blue:0.22 alpha:1.0];
    [self.view addSubview:hdr];

    _cityField = [[UITextField alloc] initWithFrame:CGRectMake(12, 58, W - 92, 34)];
    _cityField.backgroundColor = [UIColor whiteColor];
    _cityField.layer.cornerRadius = 9;
    _cityField.layer.borderWidth = 1.2;
    _cityField.layer.borderColor = [UIColor colorWithRed:0.48 green:0.82 blue:0.62 alpha:1.0].CGColor;
    _cityField.placeholder = @" Город (Москва, Алматы, London)...";
    _cityField.font = [UIFont systemFontOfSize:13.5];
    _cityField.returnKeyType = UIReturnKeySearch;
    _cityField.delegate = self;
    _cityField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8, 34)];
    _cityField.leftViewMode = UITextFieldViewModeAlways;
    [self.view addSubview:_cityField];

    UIButton *go = [UIButton buttonWithType:UIButtonTypeSystem];
    go.frame = CGRectMake(W - 74, 58, 62, 34);
    go.backgroundColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0];
    go.layer.cornerRadius = 9;
    [go setTitle:@"ПОИСК" forState:UIControlStateNormal];
    [go setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    go.titleLabel.font = [UIFont boldSystemFontOfSize:11];
    [go addTarget:self action:@selector(searchCity) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:go];

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(12, 104, W - 24, 152)];
    card.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.90];
    card.layer.cornerRadius = 16;
    card.layer.borderWidth = 1.5;
    card.layer.borderColor = [UIColor colorWithRed:0.48 green:0.84 blue:0.64 alpha:1.0].CGColor;
    [self.view addSubview:card];

    _cityLbl = [[UILabel alloc] initWithFrame:CGRectMake(12, 12, card.bounds.size.width - 24, 24)];
    _cityLbl.font = [UIFont boldSystemFontOfSize:17];
    _cityLbl.textColor = [UIColor colorWithRed:0.06 green:0.35 blue:0.18 alpha:1.0];
    _cityLbl.textAlignment = NSTextAlignmentCenter;
    [card addSubview:_cityLbl];

    _tempLbl = [[UILabel alloc] initWithFrame:CGRectMake(12, 40, card.bounds.size.width - 24, 62)];
    _tempLbl.font = [UIFont systemFontOfSize:52 weight:UIFontWeightLight];
    _tempLbl.textColor = [UIColor colorWithRed:0.10 green:0.55 blue:0.30 alpha:1.0];
    _tempLbl.textAlignment = NSTextAlignmentCenter;
    _tempLbl.text = @"--°";
    [card addSubview:_tempLbl];

    _condLbl = [[UILabel alloc] initWithFrame:CGRectMake(12, 108, card.bounds.size.width - 24, 30)];
    _condLbl.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _condLbl.textColor = [UIColor colorWithRed:0.20 green:0.48 blue:0.32 alpha:1.0];
    _condLbl.textAlignment = NSTextAlignmentCenter;
    [card addSubview:_condLbl];

    _forecastView = [[UITextView alloc] initWithFrame:CGRectMake(12, 268, W - 24, H - 280)];
    _forecastView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.86];
    _forecastView.layer.cornerRadius = 14;
    _forecastView.layer.borderWidth = 1.2;
    _forecastView.layer.borderColor = [UIColor colorWithRed:0.56 green:0.86 blue:0.68 alpha:1.0].CGColor;
    _forecastView.font = [UIFont fontWithName:@"Menlo-Regular" size:12.5] ?: [UIFont systemFontOfSize:13];
    _forecastView.textColor = [UIColor colorWithRed:0.08 green:0.32 blue:0.18 alpha:1.0];
    _forecastView.editable = NO;
    [self.view addSubview:_forecastView];

    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:@"w95_city"] ?: @"Moscow";
    _cityField.text = saved;
    [self loadCity:saved];
}

- (BOOL)textFieldShouldReturn:(UITextField *)tf { [self searchCity]; return YES; }

- (void)searchCity {
    [_cityField resignFirstResponder];
    NSString *c = [_cityField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (c.length) {
        [[NSUserDefaults standardUserDefaults] setObject:c forKey:@"w95_city"];
        [self loadCity:c];
    }
}

- (NSString *)descForWMO:(int)code {
    if (code == 0) return @"☀ Ясно";
    if (code <= 3) return @"⛅ Переменная облачность";
    if (code <= 48) return @"🌫 Туман";
    if (code <= 67) return @"🌧 Дождь";
    if (code <= 77) return @"❄ Снег";
    if (code <= 82) return @"🌦 Ливень";
    return @"⛈ Гроза";
}

- (void)loadCity:(NSString *)city {
    _cityLbl.text = [NSString stringWithFormat:@"Поиск %@...", city];
    NSString *enc = [city stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSURL *geo = [NSURL URLWithString:[NSString stringWithFormat:@"https://geocoding-api.open-meteo.com/v1/search?name=%@&count=1&language=ru", enc]];
    NSURLSession *s = [WTLS session];
    [[s dataTaskWithURL:geo completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        [s finishTasksAndInvalidate];
        NSDictionary *d = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        NSArray *res = [d isKindOfClass:[NSDictionary class]] ? d[@"results"] : nil;
        if (![res isKindOfClass:[NSArray class]] || !res.count) {
            dispatch_async(dispatch_get_main_queue(), ^{ _cityLbl.text = @"Город не найден"; });
            return;
        }
        NSDictionary *loc = res[0];
        double lat = [loc[@"latitude"] doubleValue], lon = [loc[@"longitude"] doubleValue];
        NSString *name = [NSString stringWithFormat:@"%@, %@", loc[@"name"] ?: city, loc[@"country"] ?: @""];
        NSURL *wurl = [NSURL URLWithString:[NSString stringWithFormat:
            @"https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current_weather=true&daily=temperature_2m_max,temperature_2m_min,weathercode&timezone=auto", lat, lon]];
        NSURLSession *s2 = [WTLS session];
        [[s2 dataTaskWithURL:wurl completionHandler:^(NSData *wd, NSURLResponse *wr, NSError *we) {
            [s2 finishTasksAndInvalidate];
            NSDictionary *w = wd.length ? [NSJSONSerialization JSONObjectWithData:wd options:0 error:NULL] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (![w isKindOfClass:[NSDictionary class]]) { _cityLbl.text = @"Ошибка загрузки погоды"; return; }
                NSDictionary *cw = w[@"current_weather"];
                _cityLbl.text = name;
                _tempLbl.text = [NSString stringWithFormat:@"%.0f°C", [cw[@"temperature"] doubleValue]];
                _condLbl.text = [NSString stringWithFormat:@"%@  ·  Ветер %.0f км/ч",
                                 [self descForWMO:[cw[@"weathercode"] intValue]], [cw[@"windspeed"] doubleValue]];
                NSDictionary *daily = w[@"daily"];
                NSArray *dates = daily[@"time"], *hi = daily[@"temperature_2m_max"], *lo = daily[@"temperature_2m_min"], *wc = daily[@"weathercode"];
                NSMutableString *txt = [NSMutableString stringWithString:@" ПРОГНОЗ НА 7 ДНЕЙ:\n\n"];
                for (NSUInteger i = 0; i < dates.count && i < hi.count && i < lo.count; i++) {
                    int code = (i < wc.count) ? [wc[i] intValue] : 0;
                    [txt appendFormat:@" %@  %+.0f° / %+.0f°  %@\n",
                     dates[i], [lo[i] doubleValue], [hi[i] doubleValue], [self descForWMO:code]];
                }
                _forecastView.text = txt;
            });
        }] resume];
    }] resume];
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[Weather95VC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
