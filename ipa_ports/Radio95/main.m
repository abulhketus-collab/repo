// Radio 95 — Live 90s / Lo-Fi / Synthwave / Chiptune Online Radio Player for iOS 10.0+
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>

@interface Radio95VC : UIViewController <UITableViewDataSource, UITableViewDelegate> @end
@implementation Radio95VC {
    AVPlayer *_player;
    NSArray<NSDictionary *> *_stations;
    NSInteger _playingIdx;
    UILabel *_nowLbl;
    UIButton *_stopBtn;
    UITableView *_table;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
    _playingIdx = -1;
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:NULL];
    [[AVAudioSession sharedInstance] setActive:YES error:NULL];

    _stations = @[
        @{@"name": @"Groove Salad (Lo-Fi / Chill)", @"genre": @"SomaFM · Ambient Chill", @"url": @"https://ice2.somafm.com/groovesalad-128-mp3"},
        @{@"name": @"DEF CON Radio (90s Hacker)", @"genre": @"SomaFM · Electronic", @"url": @"https://ice2.somafm.com/defcon-128-mp3"},
        @{@"name": @"Vaporwaves (90s Synthwave)", @"genre": @"SomaFM · Vaporwave", @"url": @"https://ice2.somafm.com/vaporwaves-128-mp3"},
        @{@"name": @"Space Station Soma", @"genre": @"SomaFM · Deep Space", @"url": @"https://ice2.somafm.com/spacestation-128-mp3"},
        @{@"name": @"Drone Zone (Focus / Sleep)", @"genre": @"SomaFM · Atmospheric", @"url": @"https://ice2.somafm.com/dronezone-128-mp3"},
        @{@"name": @"Lush (Dreamy 90s Vocals)", @"genre": @"SomaFM · Dream Pop", @"url": @"https://ice2.somafm.com/lush-128-mp3"},
        @{@"name": @"Beat Blender (Deep House)", @"genre": @"SomaFM · Downtempo", @"url": @"https://ice2.somafm.com/beatblender-128-mp3"},
        @{@"name": @"Secret Agent (90s Lounge)", @"genre": @"SomaFM · Spy Jazz", @"url": @"https://ice2.somafm.com/secretagent-128-mp3"}
    ];

    CGFloat W = self.view.bounds.size.width, H = self.view.bounds.size.height;
    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(12, 24, W - 24, 30)];
    hdr.text = @"📻 RADIO '95 (Live FM)";
    hdr.font = [UIFont boldSystemFontOfSize:17];
    hdr.textColor = [UIColor colorWithRed:0.07 green:0.42 blue:0.22 alpha:1.0];
    [self.view addSubview:hdr];

    UIView *box = [[UIView alloc] initWithFrame:CGRectMake(12, 60, W - 24, 72)];
    box.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.90];
    box.layer.cornerRadius = 14;
    box.layer.borderWidth = 1.5;
    box.layer.borderColor = [UIColor colorWithRed:0.20 green:0.70 blue:0.42 alpha:0.85].CGColor;
    [self.view addSubview:box];

    _nowLbl = [[UILabel alloc] initWithFrame:CGRectMake(12, 10, box.bounds.size.width - 96, 52)];
    _nowLbl.font = [UIFont boldSystemFontOfSize:13];
    _nowLbl.textColor = [UIColor colorWithRed:0.06 green:0.35 blue:0.18 alpha:1.0];
    _nowLbl.numberOfLines = 2;
    _nowLbl.text = @"Выберите волну ниже для запуска эфира";
    [box addSubview:_nowLbl];

    _stopBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _stopBtn.frame = CGRectMake(box.bounds.size.width - 78, 18, 66, 36);
    _stopBtn.backgroundColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0];
    _stopBtn.layer.cornerRadius = 9;
    [_stopBtn setTitle:@"■ STOP" forState:UIControlStateNormal];
    [_stopBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _stopBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [_stopBtn addTarget:self action:@selector(stopPlayback) forControlEvents:UIControlEventTouchUpInside];
    [box addSubview:_stopBtn];

    _table = [[UITableView alloc] initWithFrame:CGRectMake(0, 142, W, H - 142) style:UITableViewStylePlain];
    _table.backgroundColor = [UIColor clearColor];
    _table.dataSource = self; _table.delegate = self;
    _table.rowHeight = 58;
    [self.view addSubview:_table];
}

- (void)stopPlayback {
    [_player pause]; _player = nil; _playingIdx = -1;
    _nowLbl.text = @"Эфир остановлен";
    [_table reloadData];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_stations.count; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"R"];
    if (!c) {
        c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"R"];
        c.textLabel.font = [UIFont boldSystemFontOfSize:13.5];
        c.detailTextLabel.font = [UIFont systemFontOfSize:11.5];
    }
    NSDictionary *st = _stations[(NSUInteger)ip.row];
    BOOL active = (ip.row == _playingIdx);
    c.backgroundColor = active ? [UIColor colorWithRed:0.82 green:0.96 blue:0.87 alpha:1.0] : [UIColor colorWithWhite:1.0 alpha:0.86];
    c.textLabel.text = [NSString stringWithFormat:@"%@ %@", active ? @"🔊" : @"▶", st[@"name"]];
    c.textLabel.textColor = [UIColor colorWithRed:0.06 green:0.35 blue:0.18 alpha:1.0];
    c.detailTextLabel.text = st[@"genre"];
    c.detailTextLabel.textColor = [UIColor colorWithRed:0.22 green:0.52 blue:0.34 alpha:1.0];
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *st = _stations[(NSUInteger)ip.row];
    _playingIdx = ip.row;
    [_player pause];
    _player = [AVPlayer playerWithURL:[NSURL URLWithString:st[@"url"]]];
    [_player play];
    _nowLbl.text = [NSString stringWithFormat:@"🔊 В эфире:\n%@", st[@"name"]];
    [_table reloadData];
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[Radio95VC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
