// BootMode '95 — 1-Tap Recovery Mode (NVRAM auto-boot=false), Interactive Model-Aware DFU Timer & Power Utility
// Designed for jailbroken iOS 10.0 - 12.5.8 (iPhone 5s / 6 / 6s / SE / 7 / 8 / X).
// Uses MintBox setuid-root helper (/Applications/MintBox.app/MintBoxInst) for genuine NVRAM & reboot control.

#import <UIKit/UIKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import <QuartzCore/QuartzCore.h>
#import <spawn.h>
#import <sys/sysctl.h>
#import <sys/wait.h>
#import <unistd.h>

extern char **environ;

static NSString * const kMintBoxHelper = @"/Applications/MintBox.app/MintBoxInst";

static UIColor *BMBg(void)       { return [UIColor colorWithRed:0.05 green:0.09 blue:0.07 alpha:1.0]; }
static UIColor *BMCard(void)     { return [UIColor colorWithRed:0.09 green:0.16 blue:0.12 alpha:0.96]; }
static UIColor *BMBorder(void)   { return [UIColor colorWithRed:0.22 green:0.46 blue:0.33 alpha:0.85]; }
static UIColor *BMMint(void)     { return [UIColor colorWithRed:0.22 green:0.84 blue:0.50 alpha:1.0]; }
static UIColor *BMBlue(void)     { return [UIColor colorWithRed:0.14 green:0.56 blue:0.90 alpha:1.0]; }
static UIColor *BMAmber(void)    { return [UIColor colorWithRed:0.92 green:0.62 blue:0.12 alpha:1.0]; }
static UIColor *BMRed(void)      { return [UIColor colorWithRed:0.88 green:0.24 blue:0.26 alpha:1.0]; }
static UIColor *BMTextSoft(void) { return [UIColor colorWithRed:0.70 green:0.88 blue:0.77 alpha:1.0]; }

static NSString *BMHardwareMachine(void) {
    size_t sz = 0;
    sysctlbyname("hw.machine", NULL, &sz, NULL, 0);
    if (sz == 0) return @"iPhone";
    char *buf = (char *)calloc(1, sz + 1);
    sysctlbyname("hw.machine", buf, &sz, NULL, 0);
    NSString *s = [NSString stringWithUTF8String:buf] ?: @"iPhone";
    free(buf);
    return s;
}

// 0 = Home button (5s/6/6s/SE), 1 = iPhone 7/7 Plus (VolDown), 2 = iPhone 8/X+ (Vol+, Vol-, Power+Vol-)
static NSInteger BMDFUProfileForMachine(NSString *hw, NSString **outModelName) {
    NSString *m = hw ?: @"";
    if ([m isEqualToString:@"iPhone6,1"] || [m isEqualToString:@"iPhone6,2"]) { if (outModelName) *outModelName = @"iPhone 5s (A7)"; return 0; }
    if ([m isEqualToString:@"iPhone7,1"]) { if (outModelName) *outModelName = @"iPhone 6 Plus"; return 0; }
    if ([m isEqualToString:@"iPhone7,2"]) { if (outModelName) *outModelName = @"iPhone 6"; return 0; }
    if ([m isEqualToString:@"iPhone8,1"]) { if (outModelName) *outModelName = @"iPhone 6s"; return 0; }
    if ([m isEqualToString:@"iPhone8,2"]) { if (outModelName) *outModelName = @"iPhone 6s Plus"; return 0; }
    if ([m isEqualToString:@"iPhone8,4"]) { if (outModelName) *outModelName = @"iPhone SE (1 gen)"; return 0; }
    if ([m hasPrefix:@"iPhone9,"])  { if (outModelName) *outModelName = @"iPhone 7 / 7 Plus"; return 1; }
    if ([m hasPrefix:@"iPhone10,"]) { if (outModelName) *outModelName = @"iPhone 8 / X"; return 2; }
    if ([m hasPrefix:@"iPhone11,"] || [m hasPrefix:@"iPhone12,"]) { if (outModelName) *outModelName = @"iPhone XS / XR / 11"; return 2; }
    if (outModelName) *outModelName = m.length ? m : @"iPhone";
    return 0;
}

static int BMRunRootCmd(NSString *cmd, NSString **outText) {
    if (access([kMintBoxHelper fileSystemRepresentation], X_OK) != 0) {
        if (outText) *outText = @"ERR:NO_HELPER";
        return -1;
    }
    int pfd[2] = { -1, -1 };
    if (pipe(pfd) != 0) return -1;

    posix_spawn_file_actions_t act;
    posix_spawn_file_actions_init(&act);
    posix_spawn_file_actions_addclose(&act, pfd[0]);
    posix_spawn_file_actions_adddup2(&act, pfd[1], STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&act, pfd[1], STDERR_FILENO);
    posix_spawn_file_actions_addclose(&act, pfd[1]);

    char *argv[] = { (char *)"MintBoxInst", (char *)[cmd UTF8String], NULL };
    pid_t pid = 0;
    int sp = posix_spawn(&pid, [kMintBoxHelper fileSystemRepresentation], &act, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&act);
    close(pfd[1]);

    if (sp != 0 || pid <= 0) {
        close(pfd[0]);
        if (outText) *outText = [NSString stringWithFormat:@"ERR:SPAWN_%d", sp];
        return -1;
    }

    NSMutableData *buf = [NSMutableData data];
    char chunk[256];
    ssize_t n = 0;
    while ((n = read(pfd[0], chunk, sizeof(chunk))) > 0) {
        [buf appendBytes:chunk length:(NSUInteger)n];
    }
    close(pfd[0]);

    int status = 0;
    waitpid(pid, &status, 0);
    if (outText) {
        NSString *s = [[NSString alloc] initWithData:buf encoding:NSUTF8StringEncoding];
        *outText = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    }
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

#pragma mark - Interactive DFU Timer Overlay

@interface BMDFUWizardController : UIViewController
@property (nonatomic, assign) NSInteger dfuProfile; // 0=Home, 1=iPhone7, 2=iPhone8+
@property (nonatomic, copy) NSString *modelName;
@end

@implementation BMDFUWizardController {
    UILabel *_headerLbl;
    UIButton *_closeBtn;
    UILabel *_phaseBadge;
    UILabel *_timerLbl;
    UILabel *_actionLbl;
    UILabel *_subLbl;
    UIView *_btnComboView;
    UILabel *_btn1Lbl;
    UILabel *_btn2Lbl;
    UIButton *_restartBtn;
    NSTimer *_timer;
    NSArray<NSDictionary *> *_steps;
    NSInteger _stepIdx;
    NSInteger _secsLeft;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.03 green:0.06 blue:0.05 alpha:1.0];
    [[UIApplication sharedApplication] setIdleTimerDisabled:YES];

    if (self.dfuProfile == 1) {
        _steps = @[
            @{ @"sec": @4,  @"badge": @"ПОДГОТОВКА", @"act": @"Подключите USB-кабель к ПК", @"sub": @"Положите пальцы на Power и Громкость −", @"b1": @"POWER", @"b2": @"VOL −", @"c": BMAmber() },
            @{ @"sec": @8,  @"badge": @"ШАГ 1 из 2", @"act": @"ЗАЖМИТЕ Power + Громкость −", @"sub": @"Держите ОБЕ кнопки, даже когда экран погаснет!", @"b1": @"● POWER", @"b2": @"● VOL −", @"c": BMRed() },
            @{ @"sec": @10, @"badge": @"ШАГ 2 из 2", @"act": @"ОТПУСТИТЕ Power! Держите Громкость −", @"sub": @"Не отпускайте Громкость − до конца отсчёта!", @"b1": @"ОТПУСТИТЬ", @"b2": @"● ДЕРЖАТЬ VOL −", @"c": BMMint() }
        ];
    } else if (self.dfuProfile == 2) {
        _steps = @[
            @{ @"sec": @4,  @"badge": @"ПОДГОТОВКА", @"act": @"Подключите USB-кабель к ПК", @"sub": @"Приготовьтесь: быстро Громк+, быстро Громк−, затем Power", @"b1": @"VOL + / −", @"b2": @"POWER", @"c": BMAmber() },
            @{ @"sec": @10, @"badge": @"ШАГ 1 из 3", @"act": @"Громк+ → Громк− → ЗАЖМИТЕ Power", @"sub": @"Держите боковую кнопку Power, пока экран не станет чёрным", @"b1": @"—", @"b2": @"● POWER", @"c": BMRed() },
            @{ @"sec": @5,  @"badge": @"ШАГ 2 из 3", @"act": @"ДОБАВЬТЕ Громкость − (держите обе)", @"sub": @"Удерживайте Power + Громкость − ровно 5 секунд", @"b1": @"● VOL −", @"b2": @"● POWER", @"c": BMAmber() },
            @{ @"sec": @10, @"badge": @"ШАГ 3 из 3", @"act": @"ОТПУСТИТЕ Power! Держите Громкость −", @"sub": @"Держите только Громкость − — ПК увидит DFU!", @"b1": @"● VOL −", @"b2": @"ОТПУСТИТЬ", @"c": BMMint() }
        ];
    } else {
        // Classic Home-button iPhone (iPhone 5s / 6 / 6s / SE)
        _steps = @[
            @{ @"sec": @4,  @"badge": @"ПОДГОТОВКА", @"act": @"Подключите USB-кабель к ПК", @"sub": @"Положите пальцы на Power (сверху) и Home (внизу)", @"b1": @"POWER", @"b2": @"HOME", @"c": BMAmber() },
            @{ @"sec": @8,  @"badge": @"ШАГ 1 из 2", @"act": @"ЗАЖМИТЕ Power + Home ВМЕСТЕ", @"sub": @"Экран погаснет на ~4 сек — НЕ ОТПУСКАЙТЕ обе кнопки!", @"b1": @"● POWER", @"b2": @"● HOME", @"c": BMRed() },
            @{ @"sec": @10, @"badge": @"ШАГ 2 из 2", @"act": @"ОТПУСТИТЕ Power! Держите ТОЛЬКО Home!", @"sub": @"Удерживайте кнопку Home до нуля — экран останется чёрным (DFU)!", @"b1": @"ОТПУСТИТЬ", @"b2": @"● ДЕРЖАТЬ HOME", @"c": BMMint() }
        ];
    }

    _headerLbl = [[UILabel alloc] init];
    _headerLbl.font = [UIFont boldSystemFontOfSize:14.0];
    _headerLbl.textColor = BMTextSoft();
    _headerLbl.text = [NSString stringWithFormat:@"⚡ DFU МАСТЕР · %@", self.modelName ?: @"iPhone"];
    [self.view addSubview:_headerLbl];

    _closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _closeBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
    _closeBtn.layer.cornerRadius = 15.0;
    [_closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [_closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
    [_closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_closeBtn];

    _phaseBadge = [[UILabel alloc] init];
    _phaseBadge.font = [UIFont boldSystemFontOfSize:13.0];
    _phaseBadge.textColor = [UIColor whiteColor];
    _phaseBadge.textAlignment = NSTextAlignmentCenter;
    _phaseBadge.layer.cornerRadius = 12.0;
    _phaseBadge.clipsToBounds = YES;
    [self.view addSubview:_phaseBadge];

    _timerLbl = [[UILabel alloc] init];
    _timerLbl.font = [UIFont fontWithName:@"Menlo-Bold" size:84.0] ?: [UIFont boldSystemFontOfSize:84.0];
    _timerLbl.textColor = [UIColor whiteColor];
    _timerLbl.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:_timerLbl];

    _actionLbl = [[UILabel alloc] init];
    _actionLbl.font = [UIFont boldSystemFontOfSize:20.0];
    _actionLbl.textColor = [UIColor whiteColor];
    _actionLbl.textAlignment = NSTextAlignmentCenter;
    _actionLbl.numberOfLines = 3;
    [self.view addSubview:_actionLbl];

    _subLbl = [[UILabel alloc] init];
    _subLbl.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    _subLbl.textColor = BMTextSoft();
    _subLbl.textAlignment = NSTextAlignmentCenter;
    _subLbl.numberOfLines = 4;
    [self.view addSubview:_subLbl];

    _btnComboView = [[UIView alloc] init];
    [self.view addSubview:_btnComboView];

    _btn1Lbl = [self makeKeyBadge];
    _btn2Lbl = [self makeKeyBadge];
    [_btnComboView addSubview:_btn1Lbl];
    [_btnComboView addSubview:_btn2Lbl];

    _restartBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    _restartBtn.backgroundColor = [UIColor colorWithRed:0.14 green:0.30 blue:0.22 alpha:1.0];
    _restartBtn.layer.cornerRadius = 12.0;
    _restartBtn.layer.borderWidth = 1.2;
    _restartBtn.layer.borderColor = BMBorder().CGColor;
    [_restartBtn setTitle:@"↻ НАЧАТЬ ОТСЧЁТ ЗАНОВО" forState:UIControlStateNormal];
    [_restartBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _restartBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [_restartBtn addTarget:self action:@selector(startSequence) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_restartBtn];

    [self startSequence];
}

- (void)dealloc {
    [_timer invalidate];
    [[UIApplication sharedApplication] setIdleTimerDisabled:NO];
}

- (UILabel *)makeKeyBadge {
    UILabel *l = [[UILabel alloc] init];
    l.font = [UIFont boldSystemFontOfSize:13.0];
    l.textColor = [UIColor whiteColor];
    l.textAlignment = NSTextAlignmentCenter;
    l.layer.cornerRadius = 10.0;
    l.layer.borderWidth = 1.5;
    l.layer.borderColor = BMBorder().CGColor;
    l.clipsToBounds = YES;
    return l;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    CGFloat top = 26.0;
    _headerLbl.frame = CGRectMake(14, top, W - 62, 30);
    _closeBtn.frame  = CGRectMake(W - 44, top, 30, 30);

    _phaseBadge.frame = CGRectMake((W - 150) / 2.0, top + 46, 150, 26);
    _timerLbl.frame   = CGRectMake(16, top + 84, W - 32, 96);
    _actionLbl.frame  = CGRectMake(16, top + 190, W - 32, 74);
    _subLbl.frame     = CGRectMake(18, top + 270, W - 36, 72);

    _btnComboView.frame = CGRectMake(16, top + 354, W - 32, 46);
    CGFloat half = (_btnComboView.bounds.size.width - 10.0) / 2.0;
    _btn1Lbl.frame = CGRectMake(0, 0, half, 46);
    _btn2Lbl.frame = CGRectMake(half + 10.0, 0, half, 46);

    _restartBtn.frame = CGRectMake(16, H - 64, W - 32, 46);
}

- (void)startSequence {
    [_timer invalidate];
    _stepIdx = 0;
    [self applyCurrentStep];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(tick) userInfo:nil repeats:YES];
}

- (void)applyCurrentStep {
    if (_stepIdx >= (NSInteger)_steps.count) {
        [_timer invalidate];
        _timer = nil;
        AudioServicesPlaySystemSound(1057);
        _phaseBadge.text = @"ГОТОВО";
        _phaseBadge.backgroundColor = BMMint();
        _timerLbl.text = @"DFU";
        _timerLbl.textColor = BMMint();
        _actionLbl.text = @"Если экран ЧЁРНЫЙ — вы в DFU!";
        _subLbl.text = @"Проверьте на ПК (iTunes / 3uTools / Legacy iOS Kit).\nЕсли вы всё ещё видите этот экран — значит кнопку нажали поздно, нажмите «Начать заново».";
        _btn1Lbl.text = @"ВЫХОД ИЗ DFU:";
        _btn1Lbl.backgroundColor = BMCard();
        _btn2Lbl.text = @"Power+Home 10с";
        _btn2Lbl.backgroundColor = BMCard();
        return;
    }
    NSDictionary *st = _steps[(NSUInteger)_stepIdx];
    _secsLeft = [st[@"sec"] integerValue];
    UIColor *col = st[@"c"];
    _phaseBadge.text = st[@"badge"];
    _phaseBadge.backgroundColor = col;
    _timerLbl.text = [NSString stringWithFormat:@"%ld", (long)_secsLeft];
    _timerLbl.textColor = col;
    _actionLbl.text = st[@"act"];
    _subLbl.text = st[@"sub"];
    _btn1Lbl.text = st[@"b1"];
    _btn2Lbl.text = st[@"b2"];
    _btn1Lbl.backgroundColor = [st[@"b1"] hasPrefix:@"●"] ? col : BMCard();
    _btn2Lbl.backgroundColor = [st[@"b2"] hasPrefix:@"●"] ? col : BMCard();
    AudioServicesPlaySystemSound(1057);
}

- (void)tick {
    _secsLeft--;
    if (_secsLeft <= 0) {
        _stepIdx++;
        [self applyCurrentStep];
    } else {
        _timerLbl.text = [NSString stringWithFormat:@"%ld", (long)_secsLeft];
        AudioServicesPlaySystemSound(1104);
    }
}

- (void)closeTapped {
    [_timer invalidate];
    _timer = nil;
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - Main BootMode '95 Controller

@interface BootMode95VC : UIViewController
@end

@implementation BootMode95VC {
    UIScrollView *_scroll;
    UIView *_headerCard;
    UILabel *_titleLbl;
    UILabel *_deviceLbl;
    UILabel *_nvramBadge;

    UIView *_recCard;
    UILabel *_recTitle;
    UILabel *_recDesc;
    UIButton *_recBtn;
    UIButton *_clearRecBtn;

    UIView *_dfuCard;
    UILabel *_dfuTitle;
    UILabel *_dfuDesc;
    UIButton *_dfuTimerBtn;
    UIButton *_dfuHelpBtn;

    UIView *_pwrCard;
    UILabel *_pwrTitle;
    UIButton *_respringBtn;
    UIButton *_safeModeBtn;
    UIButton *_rebootBtn;

    NSString *_modelName;
    NSInteger _dfuProfile;
    BOOL _helperReady;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = BMBg();

    NSString *hw = BMHardwareMachine();
    NSString *mName = nil;
    _dfuProfile = BMDFUProfileForMachine(hw, &mName);
    _modelName = mName ?: hw;

    [self buildUI];
    [self refreshRootAndNVRAMStatus];
}

- (UIView *)makeCard {
    UIView *v = [[UIView alloc] init];
    v.backgroundColor = BMCard();
    v.layer.cornerRadius = 14.0;
    v.layer.borderWidth = 1.2;
    v.layer.borderColor = BMBorder().CGColor;
    return v;
}

- (UIButton *)makeBtn:(NSString *)title bg:(UIColor *)bg sel:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.backgroundColor = bg;
    b.layer.cornerRadius = 11.0;
    b.layer.borderWidth = 1.0;
    b.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.72;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)buildUI {
    _scroll = [[UIScrollView alloc] init];
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];

    // 1. Header + live NVRAM card
    _headerCard = [self makeCard];
    [_scroll addSubview:_headerCard];

    _titleLbl = [[UILabel alloc] init];
    _titleLbl.font = [UIFont boldSystemFontOfSize:17.0];
    _titleLbl.textColor = BMMint();
    _titleLbl.text = @"⚡ BOOTMODE '95 · RECOVERY & DFU";
    [_headerCard addSubview:_titleLbl];

    _deviceLbl = [[UILabel alloc] init];
    _deviceLbl.font = [UIFont fontWithName:@"Menlo" size:11.0] ?: [UIFont systemFontOfSize:11.0];
    _deviceLbl.textColor = [UIColor whiteColor];
    _deviceLbl.text = [NSString stringWithFormat:@"%@ · iOS %@ · UID %d",
                       _modelName, [[UIDevice currentDevice] systemVersion] ?: @"10.3.3", (int)geteuid()];
    [_headerCard addSubview:_deviceLbl];

    _nvramBadge = [[UILabel alloc] init];
    _nvramBadge.font = [UIFont boldSystemFontOfSize:11.0];
    _nvramBadge.textColor = [UIColor whiteColor];
    _nvramBadge.backgroundColor = [UIColor colorWithRed:0.14 green:0.32 blue:0.22 alpha:1.0];
    _nvramBadge.textAlignment = NSTextAlignmentCenter;
    _nvramBadge.layer.cornerRadius = 8.0;
    _nvramBadge.clipsToBounds = YES;
    _nvramBadge.text = @"Проверка root-моста и NVRAM...";
    [_headerCard addSubview:_nvramBadge];

    // 2. Recovery Mode (1-Tap Real NVRAM auto-boot=false)
    _recCard = [self makeCard];
    [_scroll addSubview:_recCard];

    _recTitle = [[UILabel alloc] init];
    _recTitle.font = [UIFont boldSystemFontOfSize:14.5];
    _recTitle.textColor = [UIColor whiteColor];
    _recTitle.text = @"🔌 RECOVERY MODE (1 КЛИК)";
    [_recCard addSubview:_recTitle];

    _recDesc = [[UILabel alloc] init];
    _recDesc.font = [UIFont systemFontOfSize:11.5];
    _recDesc.textColor = BMTextSoft();
    _recDesc.numberOfLines = 0;
    _recDesc.text = @"Записывает nvram auto-boot=false и перезагружает iPhone прямо в режим восстановления (экран кабеля iTunes / прошивка / checkm8).";
    [_recCard addSubview:_recDesc];

    _recBtn = [self makeBtn:@"🔌 ПЕРЕВЕСТИ В RECOVERY MODE" bg:BMRed() sel:@selector(enterRecoveryTapped)];
    _recBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [_recCard addSubview:_recBtn];

    _clearRecBtn = [self makeBtn:@"✓ Сбросить NVRAM (auto-boot=true)" bg:[UIColor colorWithRed:0.14 green:0.34 blue:0.24 alpha:1.0] sel:@selector(clearRecoveryTapped)];
    _clearRecBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [_recCard addSubview:_clearRecBtn];

    // 3. DFU Mode (Honest BootROM explanation + Model-Aware Interactive Countdown Wizard)
    _dfuCard = [self makeCard];
    [_scroll addSubview:_dfuCard];

    _dfuTitle = [[UILabel alloc] init];
    _dfuTitle.font = [UIFont boldSystemFontOfSize:14.5];
    _dfuTitle.textColor = [UIColor whiteColor];
    _dfuTitle.text = @"🛠 DFU MODE (ТАЙМЕР-МАСТЕР)";
    [_dfuCard addSubview:_dfuTitle];

    NSString *comboTxt = (_dfuProfile == 1) ? @"Power + Громкость− (8с) → только Громкость− (10с)"
                       : (_dfuProfile == 2) ? @"Громк+, Громк−, Power (10с) → +Громк− (5с) → только Громк− (10с)"
                                            : @"Power + Home (8с) → отпустить Power, держать Home (10с)";
    _dfuDesc = [[UILabel alloc] init];
    _dfuDesc.font = [UIFont systemFontOfSize:11.5];
    _dfuDesc.textColor = BMTextSoft();
    _dfuDesc.numberOfLines = 0;
    _dfuDesc.text = [NSString stringWithFormat:@"DFU запускается на уровне BootROM (программно без кнопок невозможен ни на одном iPhone).\n\nДля %@:\n%@", _modelName, comboTxt];
    [_dfuCard addSubview:_dfuDesc];

    _dfuTimerBtn = [self makeBtn:@"▶ ЗАПУСТИТЬ ПОСЕКУНДНЫЙ ТАЙМЕР DFU" bg:BMBlue() sel:@selector(openDFUWizard)];
    [_dfuCard addSubview:_dfuTimerBtn];

    _dfuHelpBtn = [self makeBtn:@"❓ Как выйти из Recovery / DFU" bg:[UIColor colorWithRed:0.16 green:0.26 blue:0.34 alpha:1.0] sel:@selector(showExitHelp)];
    _dfuHelpBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    [_dfuCard addSubview:_dfuHelpBtn];

    // 4. Quick Power Controls
    _pwrCard = [self makeCard];
    [_scroll addSubview:_pwrCard];

    _pwrTitle = [[UILabel alloc] init];
    _pwrTitle.font = [UIFont boldSystemFontOfSize:13.0];
    _pwrTitle.textColor = BMMint();
    _pwrTitle.text = @"⚙ БЫСТРЫЕ КОМАНДЫ ПИТАНИЯ";
    [_pwrCard addSubview:_pwrTitle];

    _respringBtn = [self makeBtn:@"↻ Respring" bg:[UIColor colorWithRed:0.14 green:0.46 blue:0.30 alpha:1.0] sel:@selector(respringTapped)];
    _safeModeBtn = [self makeBtn:@"🛡 SafeMode" bg:BMAmber() sel:@selector(safeModeTapped)];
    _rebootBtn   = [self makeBtn:@"⏻ Reboot"   bg:[UIColor colorWithRed:0.48 green:0.22 blue:0.24 alpha:1.0] sel:@selector(rebootTapped)];
    [_pwrCard addSubview:_respringBtn];
    [_pwrCard addSubview:_safeModeBtn];
    [_pwrCard addSubview:_rebootBtn];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;
    CGFloat top = 22.0;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wpartial-availability"
    if ([self.view respondsToSelector:NSSelectorFromString(@"safeAreaInsets")]) {
        top = MAX(22.0, self.view.safeAreaInsets.top + 2.0);
    }
#pragma clang diagnostic pop

    _scroll.frame = CGRectMake(0, top, W, H - top);
    CGFloat pad = 11.0;
    CGFloat cw = W - pad * 2.0;
    CGFloat y = 6.0;

    _headerCard.frame = CGRectMake(pad, y, cw, 82.0);
    _titleLbl.frame   = CGRectMake(11, 8, cw - 22, 20);
    _deviceLbl.frame  = CGRectMake(11, 30, cw - 22, 16);
    _nvramBadge.frame = CGRectMake(11, 51, cw - 22, 23);
    y = CGRectGetMaxY(_headerCard.frame) + 10.0;

    CGSize rdSz = [_recDesc sizeThatFits:CGSizeMake(cw - 22, 120)];
    CGFloat recH = 34 + rdSz.height + 10 + 44 + 8 + 34 + 12;
    _recCard.frame = CGRectMake(pad, y, cw, recH);
    _recTitle.frame = CGRectMake(11, 10, cw - 22, 20);
    _recDesc.frame  = CGRectMake(11, 33, cw - 22, rdSz.height + 2);
    CGFloat ry = CGRectGetMaxY(_recDesc.frame) + 10;
    _recBtn.frame      = CGRectMake(11, ry, cw - 22, 44);
    _clearRecBtn.frame = CGRectMake(11, ry + 52, cw - 22, 34);
    y = CGRectGetMaxY(_recCard.frame) + 10.0;

    CGSize ddSz = [_dfuDesc sizeThatFits:CGSizeMake(cw - 22, 160)];
    CGFloat dfuH = 34 + ddSz.height + 10 + 44 + 8 + 34 + 12;
    _dfuCard.frame = CGRectMake(pad, y, cw, dfuH);
    _dfuTitle.frame = CGRectMake(11, 10, cw - 22, 20);
    _dfuDesc.frame  = CGRectMake(11, 33, cw - 22, ddSz.height + 2);
    CGFloat dy = CGRectGetMaxY(_dfuDesc.frame) + 10;
    _dfuTimerBtn.frame = CGRectMake(11, dy, cw - 22, 44);
    _dfuHelpBtn.frame  = CGRectMake(11, dy + 52, cw - 22, 34);
    y = CGRectGetMaxY(_dfuCard.frame) + 10.0;

    _pwrCard.frame = CGRectMake(pad, y, cw, 78.0);
    _pwrTitle.frame = CGRectMake(11, 9, cw - 22, 18);
    CGFloat gap = 6.0;
    CGFloat bw = floor((cw - 22.0 - gap * 2.0) / 3.0);
    _respringBtn.frame = CGRectMake(11, 34, bw, 34);
    _safeModeBtn.frame = CGRectMake(11 + bw + gap, 34, bw, 34);
    _rebootBtn.frame   = CGRectMake(11 + (bw + gap) * 2.0, 34, bw, 34);
    y = CGRectGetMaxY(_pwrCard.frame) + 18.0;

    _scroll.contentSize = CGSizeMake(W, y);
}

#pragma mark - Root Helper Actions

- (void)refreshRootAndNVRAMStatus {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *out = nil;
        int rc = BMRunRootCmd(@"read-nvram", &out);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (rc == 0 && [out hasPrefix:@"OK:NVRAM:"]) {
                self->_helperReady = YES;
                NSString *val = [out substringFromIndex:9];
                BOOL isFalse = ([val rangeOfString:@"false"].location != NSNotFound);
                self->_nvramBadge.backgroundColor = isFalse ? BMAmber() : [UIColor colorWithRed:0.12 green:0.46 blue:0.28 alpha:1.0];
                self->_nvramBadge.text = isFalse
                    ? [NSString stringWithFormat:@"⚠ Root ОК · %@ (при ребуте → Recovery!)", val]
                    : [NSString stringWithFormat:@"● Root ОК · NVRAM %@", val];
            } else {
                self->_helperReady = NO;
                self->_nvramBadge.backgroundColor = [UIColor colorWithRed:0.65 green:0.32 blue:0.12 alpha:1.0];
                self->_nvramBadge.text = @"⚠ Нужен MintBox 1.10+ (переустановите из MintBox)";
            }
        });
    });
}

- (void)showAlertTitle:(NSString *)t msg:(NSString *)m {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:t message:m preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (BOOL)ensureHelperReady {
    if (_helperReady) return YES;
    [self showAlertTitle:@"Обновите MintBox '95"
                     msg:@"Для программного входа в Recovery Mode нужен системный root-мост MintBox 1.10.0+ и установка BootMode '95 напрямую через MintBox (без песочницы).\n\nОбновите MintBox 95 в Cydia/Sileo и переустановите BootMode 95!"];
    return NO;
}

- (void)enterRecoveryTapped {
    if (![self ensureHelperReady]) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"⚠ Войти в Recovery Mode?"
                                                                message:@"Будет записано nvram auto-boot=false и iPhone перезагрузится в режим восстановления (экран кабеля iTunes).\n\nЧтобы потом ВЫЙТИ из Recovery Mode, понадобится ПК с iTunes / 3uTools / Legacy iOS Kit (кнопка «Выйти из Recovery» или irecovery -n).\n\nПродолжить?"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"🔌 Перейти в Recovery" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            NSString *out = nil;
            int rc = BMRunRootCmd(@"recovery", &out);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (rc != 0) {
                    [self showAlertTitle:@"Ошибка NVRAM / Recovery" msg:[NSString stringWithFormat:@"Не удалось перевести в Recovery Mode:\n%@", out ?: @"err"]];
                }
            });
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)clearRecoveryTapped {
    if (![self ensureHelperReady]) return;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *out = nil;
        int rc = BMRunRootCmd(@"clear-recovery", &out);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self refreshRootAndNVRAMStatus];
            if (rc == 0) {
                [self showAlertTitle:@"Готово ✓" msg:@"Записано nvram auto-boot=true. iPhone будет загружаться в обычном режиме."];
            } else {
                [self showAlertTitle:@"Ошибка" msg:out ?: @"Не удалось сбросить NVRAM."];
            }
        });
    });
}

- (void)openDFUWizard {
    BMDFUWizardController *vc = [[BMDFUWizardController alloc] init];
    vc.dfuProfile = _dfuProfile;
    vc.modelName = _modelName;
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)showExitHelp {
    NSString *msg =
        @"1) Выход из DFU Mode (чёрный экран):\n"
        @"Зажмите Power + Home (на iPhone 7: Power + Громк−) на 10 секунд, пока не появится яблоко Apple.\n\n"
        @"2) Выход из Recovery Mode (экран кабеля iTunes):\n"
        @"Подключите iPhone к ПК → откройте 3uTools (кнопка «Выйти из восстановления»), Legacy iOS Kit, или выполните в терминале ПК:\n"
        @"irecovery -n";
    [self showAlertTitle:@"Как выйти из Recovery / DFU" msg:msg];
}

- (void)confirmPowerCmd:(NSString *)cmd title:(NSString *)title msg:(NSString *)msg {
    if (![self ensureHelperReady]) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Выполнить" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            NSString *out = nil;
            int rc = BMRunRootCmd(cmd, &out);
            if (rc != 0) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self showAlertTitle:@"Ошибка" msg:out ?: @"Не удалось выполнить команду."];
                });
            }
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)respringTapped { [self confirmPowerCmd:@"respring" title:@"↻ Respring" msg:@"Перезапустить рабочий стол SpringBoard?"]; }
- (void)safeModeTapped { [self confirmPowerCmd:@"safemode" title:@"🛡 Safe Mode" msg:@"Перевести SpringBoard в безопасный режим Cydia Substrate (Safe Mode)?"]; }
- (void)rebootTapped   { [self confirmPowerCmd:@"reboot"   title:@"⏻ Перезагрузка" msg:@"Перезагрузить iPhone в обычном режиме? (После ребута на semi-untethered джейлбрейке нужно будет заново активировать джейлбрейк)."]; }

@end

@interface BootMode95AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation BootMode95AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [BootMode95VC new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([BootMode95AppDelegate class]));
    }
}
