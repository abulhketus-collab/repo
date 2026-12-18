#import "CocxaceSettingsController.h"
#import <CoreFoundation/CoreFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <spawn.h>
#import <math.h>

#pragma mark - Helpers

static id CSReadPref(NSString *domain, NSString *key) {
    if (!domain.length || !key.length) return nil;
    CFTypeRef raw = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)domain);
    if (!raw) return nil;
    return (__bridge_transfer id)raw;
}

static void CSWritePref(NSString *domain, NSString *key, id value) {
    if (!domain.length || !key.length) return;
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)domain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
}

static void CSPostDarwin(NSString *name) {
    if (!name.length) return;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)name,
                                         NULL,
                                         NULL,
                                         YES);
}

static BOOL CSBoolFromObject(id obj, BOOL fallback) {
    if (!obj) return fallback;
    if ([obj isKindOfClass:[NSNumber class]]) return [(NSNumber *)obj boolValue];
    if ([obj isKindOfClass:[NSString class]]) return [(NSString *)obj boolValue];
    return fallback;
}

static double CSDoubleFromObject(id obj, double fallback) {
    if (!obj) return fallback;
    if ([obj isKindOfClass:[NSNumber class]]) return [(NSNumber *)obj doubleValue];
    if ([obj isKindOfClass:[NSString class]]) return [(NSString *)obj doubleValue];
    return fallback;
}

static BOOL CSValuesEqual(id a, id b) {
    if (a == b) return YES;
    if (!a || !b) return NO;
    if ([a isKindOfClass:[NSNumber class]] && [b isKindOfClass:[NSNumber class]]) {
        return fabs([(NSNumber *)a doubleValue] - [(NSNumber *)b doubleValue]) < 0.0001;
    }
    if ([a isKindOfClass:[NSString class]] && [b isKindOfClass:[NSString class]]) {
        return [(NSString *)a isEqualToString:(NSString *)b];
    }
    return [[a description] isEqualToString:[b description]];
}

#pragma mark - Model

@interface CSSection : NSObject
@property (nonatomic, copy) NSString *header;
@property (nonatomic, copy) NSString *footer;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *rows;
@end

@implementation CSSection
- (instancetype)init {
    self = [super init];
    if (self) { _rows = [NSMutableArray array]; }
    return self;
}
@end

#pragma mark - Link-list picker

@interface CSListPickerController : UITableViewController
@property (nonatomic, copy) NSString *pickerTitle;
@property (nonatomic, strong) NSArray *titles;
@property (nonatomic, strong) NSArray *values;
@property (nonatomic, strong) id selectedValue;
@property (nonatomic, copy) void (^onPick)(id value);
@end

@implementation CSListPickerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.pickerTitle ?: @"Select";
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)MIN(self.titles.count, self.values.count);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"CSPickCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
    }
    id title = self.titles[(NSUInteger)indexPath.row];
    id val = self.values[(NSUInteger)indexPath.row];
    cell.textLabel.text = [title description];
    cell.textLabel.numberOfLines = 0;
    cell.accessoryType = CSValuesEqual(val, self.selectedValue) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    id val = self.values[(NSUInteger)indexPath.row];
    self.selectedValue = val;
    [tableView reloadData];
    if (self.onPick) self.onPick(val);
    [self.navigationController popViewControllerAnimated:YES];
}

@end

#pragma mark - Slider cell

@interface CSSliderCell : UITableViewCell
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, assign) double interval;
@property (nonatomic, copy) void (^onValueChanged)(double value, BOOL finished);
@end

@implementation CSSliderCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _nameLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _nameLabel.font = [UIFont systemFontOfSize:15.0];
        _nameLabel.textColor = [UIColor blackColor];
        [self.contentView addSubview:_nameLabel];

        _valueLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _valueLabel.font = [UIFont monospacedDigitSystemFontOfSize:14.0 weight:UIFontWeightSemibold];
        _valueLabel.textColor = [UIColor colorWithRed:0.0 green:0.48 blue:1.0 alpha:1.0];
        _valueLabel.textAlignment = NSTextAlignmentRight;
        [self.contentView addSubview:_valueLabel];

        _slider = [[UISlider alloc] initWithFrame:CGRectZero];
        [_slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        [_slider addTarget:self action:@selector(sliderEnded:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [self.contentView addSubview:_slider];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    _nameLabel.frame = CGRectMake(16.0, 8.0, w - 96.0, 22.0);
    _valueLabel.frame = CGRectMake(w - 76.0, 8.0, 60.0, 22.0);
    _slider.frame = CGRectMake(16.0, 32.0, w - 32.0, 30.0);
}

- (double)snappedValue:(double)raw {
    if (self.interval > 0.0001) {
        raw = round(raw / self.interval) * self.interval;
    }
    if (raw < self.slider.minimumValue) raw = self.slider.minimumValue;
    if (raw > self.slider.maximumValue) raw = self.slider.maximumValue;
    return raw;
}

- (void)updateValueText:(double)v {
    if (fabs(v - round(v)) < 0.05) {
        self.valueLabel.text = [NSString stringWithFormat:@"%.0f", v];
    } else {
        self.valueLabel.text = [NSString stringWithFormat:@"%.1f", v];
    }
}

- (void)sliderChanged:(UISlider *)sender {
    double v = [self snappedValue:sender.value];
    [self updateValueText:v];
    if (self.onValueChanged) self.onValueChanged(v, NO);
}

- (void)sliderEnded:(UISlider *)sender {
    double v = [self snappedValue:sender.value];
    sender.value = (float)v;
    [self updateValueText:v];
    if (self.onValueChanged) self.onValueChanged(v, YES);
}

@end

#pragma mark - Edit text cell

@interface CSEditTextCell : UITableViewCell <UITextFieldDelegate>
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UITextField *textField;
@property (nonatomic, copy) void (^onTextChanged)(NSString *text);
@end

@implementation CSEditTextCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _nameLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _nameLabel.font = [UIFont systemFontOfSize:15.0];
        _nameLabel.textColor = [UIColor blackColor];
        [self.contentView addSubview:_nameLabel];

        _textField = [[UITextField alloc] initWithFrame:CGRectZero];
        _textField.font = [UIFont systemFontOfSize:15.0];
        _textField.textAlignment = NSTextAlignmentRight;
        _textField.returnKeyType = UIReturnKeyDone;
        _textField.clearButtonMode = UITextFieldViewModeWhileEditing;
        _textField.autocorrectionType = UITextAutocorrectionTypeNo;
        _textField.delegate = self;
        [_textField addTarget:self action:@selector(textDidChange:) forControlEvents:UIControlEventEditingChanged];
        [self.contentView addSubview:_textField];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat h = self.contentView.bounds.size.height;
    _nameLabel.frame = CGRectMake(16.0, 0.0, 130.0, h);
    _textField.frame = CGRectMake(150.0, 0.0, MAX(80.0, w - 166.0), h);
}

- (void)textDidChange:(UITextField *)tf {
    if (self.onTextChanged) self.onTextChanged(tf.text ?: @"");
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    if (self.onTextChanged) self.onTextChanged(textField.text ?: @"");
    return YES;
}

@end

#pragma mark - Main settings controller

@interface CocxaceSettingsController ()
@property (nonatomic, copy) NSString *settingsTitle;
@property (nonatomic, copy) NSString *domain;
@property (nonatomic, copy) NSString *bundlePath;
@property (nonatomic, copy) NSString *reloadNotification;
@property (nonatomic, assign) BOOL isModal;
@property (nonatomic, strong) NSDictionary<NSString *, id> *resetDefaultsMap;
@property (nonatomic, copy) CocxacePresetHandler presetHandler;
@property (nonatomic, strong) NSMutableArray<CSSection *> *sections;
@property (nonatomic, copy) NSString *loadError;
@end

@implementation CocxaceSettingsController

- (instancetype)initWithTitle:(NSString *)title
                       domain:(NSString *)domain
                   bundlePath:(NSString *)bundlePath
           reloadNotification:(NSString *)reloadNotification
                        modal:(BOOL)isModal
                resetDefaults:(NSDictionary<NSString *, id> *)resetDefaults
                presetHandler:(CocxacePresetHandler)presetHandler {
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) {
        _settingsTitle = [title copy] ?: @"Settings";
        _domain = [domain copy] ?: @"";
        _bundlePath = [bundlePath copy] ?: @"";
        _reloadNotification = [reloadNotification copy] ?: @"";
        _isModal = isModal;
        _resetDefaultsMap = [resetDefaults copy] ?: @{};
        _presetHandler = [presetHandler copy];
        _sections = [NSMutableArray array];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.settingsTitle;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;

    if (self.isModal) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Close"
                                                                                 style:UIBarButtonItemStylePlain
                                                                                target:self
                                                                                action:@selector(exitTapped)];
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                               target:self
                                                                                               action:@selector(exitTapped)];
    } else {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Close"
                                                                                  style:UIBarButtonItemStyleDone
                                                                                 target:self
                                                                                 action:@selector(exitTapped)];
    }

    [self loadPlistSpecifiers];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (void)exitTapped {
    [self.view endEditing:YES];
    if (self.isModal || self.presentingViewController) {
        void (^cb)(void) = self.onDismiss;
        [self dismissViewControllerAnimated:YES completion:^{
            if (cb) cb();
        }];
        return;
    }
    UIApplication *app = [UIApplication sharedApplication];
    SEL suspendSel = NSSelectorFromString(@"suspend");
    if ([app respondsToSelector:suspendSel]) {
        @try {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            [app performSelector:suspendSel];
#pragma clang diagnostic pop
            return;
        } @catch (NSException *e) {
        }
    }
    exit(0);
}

- (void)loadPlistSpecifiers {
    [self.sections removeAllObjects];
    self.loadError = nil;

    NSString *path = [[NSBundle mainBundle] pathForResource:@"Root" ofType:@"plist"];
    if (!path.length || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        if (self.bundlePath.length) {
            path = [self.bundlePath stringByAppendingPathComponent:@"Root.plist"];
        }
    }
    NSDictionary *plist = path.length ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
    NSArray *items = [plist[@"items"] isKindOfClass:[NSArray class]] ? plist[@"items"] : nil;
    if (!items.count) {
        self.loadError = @"Settings schema (Root.plist) could not be found. Reinstall package and respring.";
        return;
    }

    CSSection *current = nil;
    for (id raw in items) {
        if (![raw isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *item = (NSDictionary *)raw;
        NSString *cellType = item[@"cell"] ?: @"";
        if ([cellType isEqualToString:@"PSGroupCell"]) {
            current = [[CSSection alloc] init];
            current.header = [item[@"label"] isKindOfClass:[NSString class]] ? item[@"label"] : nil;
            current.footer = [item[@"footerText"] isKindOfClass:[NSString class]] ? item[@"footerText"] : nil;
            [self.sections addObject:current];
        } else {
            if (!current) {
                current = [[CSSection alloc] init];
                [self.sections addObject:current];
            }
            [current.rows addObject:item];
        }
    }
}

- (NSString *)domainForRow:(NSDictionary *)row {
    NSString *d = row[@"defaults"];
    return (d.length > 0) ? d : self.domain;
}

- (NSString *)notificationForRow:(NSDictionary *)row {
    NSString *n = row[@"PostNotification"];
    return (n.length > 0) ? n : self.reloadNotification;
}

- (id)defaultValueForRow:(NSDictionary *)row {
    id d = row[@"default"];
    if (d != nil) return d;
    NSString *key = row[@"key"];
    if (key.length && self.resetDefaultsMap[key] != nil) {
        return self.resetDefaultsMap[key];
    }
    return nil;
}

#pragma mark - Actions

- (void)performResetImmediate:(BOOL)showToast {
    NSString *dom = self.domain;
    if (dom.length && self.resetDefaultsMap.count) {
        for (NSString *key in self.resetDefaultsMap) {
            CSWritePref(dom, key, self.resetDefaultsMap[key]);
        }
        CSPostDarwin(self.reloadNotification);
    }
    [self.tableView reloadData];
    if (showToast) {
        UIAlertController *done = [UIAlertController alertControllerWithTitle:self.settingsTitle
                                                                      message:@"All settings have been restored to defaults."
                                                               preferredStyle:UIAlertControllerStyleAlert];
        [done addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:done animated:YES completion:nil];
    }
}

- (void)promptResetDefaults {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.settingsTitle
                                                                   message:@"Reset all settings to defaults?"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Reset" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [self performResetImmediate:YES];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)promptRespring {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.settingsTitle
                                                                   message:@"Respring SpringBoard to apply changes?"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Respring" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        pid_t pid = 0;
        const char *argv[] = {"killall", "-9", "SpringBoard", NULL};
        posix_spawn(&pid, "/usr/bin/killall", NULL, NULL, (char *const *)argv, NULL);
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)triggerTestChime {
    AudioServicesPlaySystemSound(1005);
    CSPostDarwin(@"com.cocxace.glint/test");
    CSPostDarwin(self.reloadNotification);
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    if (self.loadError.length) return 1;
    return (NSInteger)self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.loadError.length) return 1;
    return (NSInteger)self.sections[(NSUInteger)section].rows.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (self.loadError.length) return @"Status";
    NSString *h = self.sections[(NSUInteger)section].header;
    return h.length ? h : nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (self.loadError.length) return nil;
    NSString *f = self.sections[(NSUInteger)section].footer;
    return f.length ? f : nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.loadError.length) return 80.0;
    NSDictionary *row = self.sections[(NSUInteger)indexPath.section].rows[(NSUInteger)indexPath.row];
    NSString *type = row[@"cell"] ?: @"";
    if ([type isEqualToString:@"PSSliderCell"]) return 68.0;
    return 46.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.loadError.length) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.textLabel.text = self.loadError;
        cell.textLabel.numberOfLines = 0;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    NSDictionary *row = self.sections[(NSUInteger)indexPath.section].rows[(NSUInteger)indexPath.row];
    NSString *type = row[@"cell"] ?: @"";
    NSString *label = row[@"label"] ?: @"";
    NSString *key = row[@"key"] ?: @"";
    NSString *dom = [self domainForRow:row];
    NSString *notif = [self notificationForRow:row];

    if ([type isEqualToString:@"PSSwitchCell"]) {
        static NSString *cid = @"CSSwitchCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
        cell.textLabel.text = label;
        cell.textLabel.numberOfLines = 1;
        cell.textLabel.adjustsFontSizeToFitWidth = YES;
        cell.textLabel.minimumScaleFactor = 0.75;

        UISwitch *sw = [cell.accessoryView isKindOfClass:[UISwitch class]] ? (UISwitch *)cell.accessoryView : [[UISwitch alloc] init];
        [sw removeTarget:nil action:NULL forControlEvents:UIControlEventValueChanged];
        BOOL defVal = CSBoolFromObject([self defaultValueForRow:row], NO);
        id stored = CSReadPref(dom, key);
        sw.on = CSBoolFromObject(stored, defVal);
        sw.tag = (indexPath.section << 16) | (indexPath.row & 0xFFFF);
        [sw addTarget:self action:@selector(switchToggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.accessoryType = UITableViewCellAccessoryNone;
        return cell;
    }

    if ([type isEqualToString:@"PSSliderCell"]) {
        static NSString *cid = @"CSSliderCell";
        CSSliderCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
        if (!cell) {
            cell = [[CSSliderCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
        }
        double minV = CSDoubleFromObject(row[@"min"], 0.0);
        double maxV = CSDoubleFromObject(row[@"max"], 100.0);
        double interval = CSDoubleFromObject(row[@"interval"], 1.0);
        double defV = CSDoubleFromObject([self defaultValueForRow:row], (minV + maxV) * 0.5);
        double val = CSDoubleFromObject(CSReadPref(dom, key), defV);
        if (val < minV) val = minV;
        if (val > maxV) val = maxV;

        cell.nameLabel.text = label;
        cell.interval = interval;
        cell.slider.minimumValue = (float)minV;
        cell.slider.maximumValue = (float)maxV;
        cell.slider.value = (float)val;
        [cell updateValueText:val];
        cell.onValueChanged = ^(double newVal, BOOL finished) {
            CSWritePref(dom, key, @(newVal));
            if (finished) {
                CSPostDarwin(notif);
            }
        };
        return cell;
    }

    if ([type isEqualToString:@"PSLinkListCell"]) {
        static NSString *cid = @"CSLinkCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
        }
        cell.textLabel.text = label;
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

        id stored = CSReadPref(dom, key);
        id effective = (stored != nil) ? stored : [self defaultValueForRow:row];
        NSArray *titles = [row[@"validTitles"] isKindOfClass:[NSArray class]] ? row[@"validTitles"] : @[];
        NSArray *values = [row[@"validValues"] isKindOfClass:[NSArray class]] ? row[@"validValues"] : @[];
        NSString *display = effective ? [effective description] : @"";
        for (NSUInteger i = 0; i < titles.count && i < values.count; i++) {
            if (CSValuesEqual(values[i], effective)) {
                display = [titles[i] description];
                break;
            }
        }
        cell.detailTextLabel.text = display;
        return cell;
    }

    if ([type isEqualToString:@"PSEditTextCell"]) {
        static NSString *cid = @"CSEditCell";
        CSEditTextCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
        if (!cell) {
            cell = [[CSEditTextCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
        }
        cell.nameLabel.text = label;
        id stored = CSReadPref(dom, key);
        NSString *text = [stored isKindOfClass:[NSString class]] ? (NSString *)stored : @"";
        if (!text.length && [row[@"default"] isKindOfClass:[NSString class]]) {
            text = row[@"default"];
        }
        cell.textField.text = text;
        cell.textField.placeholder = [row[@"placeholder"] isKindOfClass:[NSString class]] ? row[@"placeholder"] : @"";
        cell.onTextChanged = ^(NSString *newText) {
            CSWritePref(dom, key, newText ?: @"");
            CSPostDarwin(notif);
        };
        return cell;
    }

    static NSString *cid = @"CSButtonCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
    }
    cell.textLabel.text = label;
    cell.textLabel.textAlignment = NSTextAlignmentCenter;
    NSString *action = row[@"action"] ?: @"";
    if ([action isEqualToString:@"resetDefaults"] || [action isEqualToString:@"respring"]) {
        cell.textLabel.textColor = [UIColor colorWithRed:0.90 green:0.20 blue:0.20 alpha:1.0];
    } else {
        cell.textLabel.textColor = [UIColor colorWithRed:0.0 green:0.48 blue:1.0 alpha:1.0];
    }
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    return cell;
}

#pragma mark - Control callbacks & row selection

- (void)switchToggled:(UISwitch *)sender {
    NSInteger sec = (sender.tag >> 16) & 0x7FFF;
    NSInteger r = sender.tag & 0xFFFF;
    if (sec < 0 || (NSUInteger)sec >= self.sections.count) return;
    CSSection *section = self.sections[(NSUInteger)sec];
    if (r < 0 || (NSUInteger)r >= section.rows.count) return;
    NSDictionary *row = section.rows[(NSUInteger)r];
    NSString *key = row[@"key"] ?: @"";
    NSString *dom = [self domainForRow:row];
    NSString *notif = [self notificationForRow:row];

    if ([key isEqualToString:@"resetDefaults"] && sender.isOn) {
        [sender setOn:NO animated:YES];
        [self performResetImmediate:NO];
        return;
    }

    CSWritePref(dom, key, sender.isOn ? @YES : @NO);
    CSPostDarwin(notif);
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self.view endEditing:YES];
    if (self.loadError.length) return;

    NSDictionary *row = self.sections[(NSUInteger)indexPath.section].rows[(NSUInteger)indexPath.row];
    NSString *type = row[@"cell"] ?: @"";
    NSString *key = row[@"key"] ?: @"";
    NSString *dom = [self domainForRow:row];
    NSString *notif = [self notificationForRow:row];

    if ([type isEqualToString:@"PSLinkListCell"]) {
        CSListPickerController *picker = [[CSListPickerController alloc] initWithStyle:UITableViewStyleGrouped];
        picker.pickerTitle = row[@"label"] ?: @"Select";
        picker.titles = [row[@"validTitles"] isKindOfClass:[NSArray class]] ? row[@"validTitles"] : @[];
        picker.values = [row[@"validValues"] isKindOfClass:[NSArray class]] ? row[@"validValues"] : @[];
        id stored = CSReadPref(dom, key);
        picker.selectedValue = (stored != nil) ? stored : [self defaultValueForRow:row];
        __weak typeof(self) weakSelf = self;
        picker.onPick = ^(id value) {
            CSWritePref(dom, key, value);
            if (([key isEqualToString:@"preset"] || [key isEqualToString:@"profile"]) && weakSelf.presetHandler) {
                weakSelf.presetHandler([value integerValue], dom);
            }
            CSPostDarwin(notif);
        };
        [self.navigationController pushViewController:picker animated:YES];
        return;
    }

    if ([type isEqualToString:@"PSButtonCell"]) {
        NSString *action = row[@"action"] ?: @"";
        if ([action isEqualToString:@"resetDefaults"]) {
            [self promptResetDefaults];
        } else if ([action isEqualToString:@"respring"]) {
            [self promptRespring];
        } else if ([action isEqualToString:@"testAudioChimeBell"]) {
            [self triggerTestChime];
        }
    }
}

@end
