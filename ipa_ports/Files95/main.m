// Files 95 — Retro White-Green File Explorer & Viewer for Jailbroken iOS 10.0-12.5
#import <UIKit/UIKit.h>

@interface Files95VC : UITableViewController
@property (nonatomic, copy) NSString *currentPath;
@end

@implementation Files95VC {
    NSArray<NSString *> *_items;
}

- (instancetype)initWithPath:(NSString *)path {
    self = [super initWithStyle:UITableViewStylePlain];
    if (self) { _currentPath = path ?: @"/var/mobile"; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [self.currentPath lastPathComponent] ?: @"/";
    self.tableView.backgroundColor = [UIColor colorWithRed:0.93 green:0.98 blue:0.95 alpha:1.0];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Downloads" style:UIBarButtonItemStylePlain target:self action:@selector(goDownloads)];
    [self reloadFiles];
}

- (void)goDownloads {
    Files95VC *vc = [[Files95VC alloc] initWithPath:@"/var/mobile/Media/Downloads"];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)reloadFiles {
    NSArray *raw = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:self.currentPath error:NULL] ?: @[];
    _items = [raw sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return (NSInteger)_items.count; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"F"];
    if (!c) {
        c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"F"];
        c.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.88];
        c.textLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
        c.textLabel.textColor = [UIColor colorWithRed:0.06 green:0.32 blue:0.17 alpha:1.0];
        c.detailTextLabel.font = [UIFont systemFontOfSize:11];
        c.detailTextLabel.textColor = [UIColor colorWithRed:0.26 green:0.54 blue:0.38 alpha:1.0];
    }
    NSString *name = _items[(NSUInteger)ip.row];
    NSString *full = [self.currentPath stringByAppendingPathComponent:name];
    BOOL isDir = NO;
    [[NSFileManager defaultManager] fileExistsAtPath:full isDirectory:&isDir];
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:full error:NULL];
    unsigned long long sz = [attr[NSFileSize] unsignedLongLongValue];
    c.textLabel.text = [NSString stringWithFormat:@"%@ %@", isDir ? @"📁" : @"📄", name];
    c.detailTextLabel.text = isDir ? @"Папка" : [NSString stringWithFormat:@"%.1f KB", (double)sz / 1024.0];
    c.accessoryType = isDir ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSString *full = [self.currentPath stringByAppendingPathComponent:_items[(NSUInteger)ip.row]];
    BOOL isDir = NO;
    [[NSFileManager defaultManager] fileExistsAtPath:full isDirectory:&isDir];
    if (isDir) {
        [self.navigationController pushViewController:[[Files95VC alloc] initWithPath:full] animated:YES];
        return;
    }
    NSString *ext = full.pathExtension.lowercaseString;
    if ([ext isEqualToString:@"png"] || [ext isEqualToString:@"jpg"] || [ext isEqualToString:@"jpeg"]) {
        UIViewController *ivc = [[UIViewController alloc] init];
        ivc.title = full.lastPathComponent;
        ivc.view.backgroundColor = [UIColor whiteColor];
        UIImageView *iv = [[UIImageView alloc] initWithFrame:ivc.view.bounds];
        iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.image = [UIImage imageWithContentsOfFile:full];
        [ivc.view addSubview:iv];
        [self.navigationController pushViewController:ivc animated:YES];
        return;
    }
    NSString *txt = [NSString stringWithContentsOfFile:full encoding:NSUTF8StringEncoding error:NULL];
    if (txt.length) {
        UIViewController *tvc = [[UIViewController alloc] init];
        tvc.title = full.lastPathComponent;
        UITextView *v = [[UITextView alloc] initWithFrame:tvc.view.bounds];
        v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        v.editable = NO;
        v.font = [UIFont fontWithName:@"Menlo-Regular" size:12] ?: [UIFont systemFontOfSize:12];
        v.text = (txt.length > 60000) ? [txt substringToIndex:60000] : txt;
        [tvc.view addSubview:v];
        [self.navigationController pushViewController:tvc animated:YES];
    } else {
        UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:full]] applicationActivities:nil];
        [self presentViewController:av animated:YES completion:nil];
    }
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[[Files95VC alloc] initWithPath:@"/var/mobile"]];
    nav.navigationBar.barTintColor = [UIColor colorWithRed:0.16 green:0.68 blue:0.40 alpha:1.0];
    nav.navigationBar.tintColor = [UIColor whiteColor];
    nav.navigationBar.titleTextAttributes = @{ NSForegroundColorAttributeName: [UIColor whiteColor] };
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char *argv[]) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"AppDelegate"); } }
