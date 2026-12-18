#import "MintBoxCatalog.h"
#import <CoreFoundation/CoreFoundation.h>
#import <objc/message.h>
#import <time.h>

static NSString * const kMintBoxDefaultCatalogURL = @"https://abulhketus-collab.github.io/repo/store/catalog.json";
static NSString * const kMintBoxCacheFile = @"mintbox_catalog_cache.json";

static NSString *MBStr(NSDictionary *d, NSString *k, NSString *def) {
    id v = d[k];
    if ([v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0) return (NSString *)v;
    return def;
}

@implementation MintBoxEntry

+ (nullable instancetype)entryFromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    NSString *name = MBStr(dict, @"name", @"");
    NSString *ipaURL = MBStr(dict, @"ipaURL", @"");
    if (!name.length || !ipaURL.length) return nil;

    MintBoxEntry *e = [[MintBoxEntry alloc] init];
    e.entryId = MBStr(dict, @"id", [[name lowercaseString] stringByReplacingOccurrencesOfString:@" " withString:@"_"]);
    e.name = name;
    e.subtitle = MBStr(dict, @"subtitle", @"Legacy iOS IPA");
    e.summary = MBStr(dict, @"summary", e.subtitle);
    e.category = MBStr(dict, @"category", @"tools");
    e.categoryBadge = MBStr(dict, @"categoryBadge", @"APP");
    e.version = MBStr(dict, @"version", @"1.0");
    e.minIOS = MBStr(dict, @"minIOS", @"10.0");
    e.arch = MBStr(dict, @"arch", @"arm64");
    e.sizeText = MBStr(dict, @"size", @"? MB");
    e.developer = MBStr(dict, @"developer", @"Open Source");
    e.bundleId = MBStr(dict, @"bundleId", @"");
    e.ipaURL = ipaURL;
    e.iconName = MBStr(dict, @"iconName", @"");
    e.iconURL = MBStr(dict, @"iconURL", @"");
    e.accentHex = MBStr(dict, @"accentHex", @"#39FF7A");
    id portFlag = dict[@"isModernPort"];
    e.isModernPort = [portFlag respondsToSelector:@selector(boolValue)] ? [portFlag boolValue] : NO;
    e.portNote = MBStr(dict, @"portNote", @"");
    return e;
}

@end

@implementation MintBoxCatalog

+ (BOOL)isAppSyncUnifiedInstalled {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *paths = @[
        @"/Library/MobileSubstrate/DynamicLibraries/AppSyncUnified-installd.dylib",
        @"/Library/MobileSubstrate/DynamicLibraries/AppSyncUnified-FrontBoard.dylib",
        @"/usr/lib/TweakInject/AppSyncUnified-installd.dylib",
        @"/var/lib/dpkg/info/ai.akemi.appsyncunified.list",
        @"/var/lib/dpkg/info/net.angelxwind.appsyncunified.list",
        @"/usr/bin/appinst"
    ];
    for (NSString *p in paths) {
        if ([fm fileExistsAtPath:p]) return YES;
    }
    return NO;
}

+ (BOOL)isAppInstalledWithBundleId:(NSString *)bundleId {
    if (!bundleId.length) return NO;
    @try {
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        if (wsCls && [wsCls respondsToSelector:@selector(defaultWorkspace)]) {
            id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
            SEL checkSel = NSSelectorFromString(@"applicationIsInstalled:");
            if (ws && [ws respondsToSelector:checkSel]) {
                return ((BOOL (*)(id, SEL, id))objc_msgSend)(ws, checkSel, bundleId);
            }
        }
    } @catch (NSException *e) {
    }
    return NO;
}

+ (NSString *)catalogURLString {
    CFTypeRef raw = CFPreferencesCopyAppValue(CFSTR("catalogURL"), CFSTR("com.cocxace.mintbox"));
    if (raw) {
        if (CFGetTypeID(raw) == CFStringGetTypeID()) {
            NSString *s = [(__bridge_transfer NSString *)raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([s hasPrefix:@"http://"] || [s hasPrefix:@"https://"]) {
                return s;
            }
        } else {
            CFRelease(raw);
        }
    }
    return kMintBoxDefaultCatalogURL;
}

+ (NSString *)cachePath {
    NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *base = dirs.firstObject ?: NSTemporaryDirectory();
    return [base stringByAppendingPathComponent:kMintBoxCacheFile];
}

+ (NSArray<MintBoxEntry *> *)parseCatalogData:(NSData *)data {
    if (!data.length) return @[];
    NSError *err = nil;
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (!json || err) return @[];
    NSArray *items = nil;
    if ([json isKindOfClass:[NSDictionary class]]) {
        items = ((NSDictionary *)json)[@"apps"];
    } else if ([json isKindOfClass:[NSArray class]]) {
        items = (NSArray *)json;
    }
    if (![items isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray<MintBoxEntry *> *out = [NSMutableArray arrayWithCapacity:items.count];
    for (id raw in items) {
        MintBoxEntry *entry = [MintBoxEntry entryFromDictionary:raw];
        if (entry) [out addObject:entry];
    }
    return [out copy];
}

+ (NSArray<MintBoxEntry *> *)loadLocalCatalog {
    // Prefer cached remote catalog if valid, otherwise fall back to bundled catalog.json
    NSData *cached = [NSData dataWithContentsOfFile:[self cachePath]];
    NSArray<MintBoxEntry *> *parsed = [self parseCatalogData:cached];
    if (parsed.count > 0) return parsed;

    NSString *bundledPath = [[NSBundle mainBundle] pathForResource:@"catalog" ofType:@"json"];
    if (bundledPath.length) {
        NSData *bundled = [NSData dataWithContentsOfFile:bundledPath];
        parsed = [self parseCatalogData:bundled];
        if (parsed.count > 0) return parsed;
    }
    return @[];
}

+ (void)fetchRemoteCatalogWithCompletion:(void (^)(NSArray<MintBoxEntry *> * _Nullable entries, NSString * _Nullable errorMsg))completion {
    NSString *urlStr = [self catalogURLString];
    NSString *sep = ([urlStr rangeOfString:@"?"].location == NSNotFound) ? @"?" : @"&";
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@%@ts=%ld", urlStr, sep, (long)time(NULL)]];
    if (!url) {
        if (completion) completion(nil, @"Неверный URL каталога");
        return;
    }

    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = 15.0;
    cfg.timeoutIntervalForResource = 25.0;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg];

    NSURLSessionDataTask *task = [session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error || !data.length) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, error.localizedDescription ?: @"Нет ответа от сервера");
            });
            return;
        }
        NSArray<MintBoxEntry *> *entries = [self parseCatalogData:data];
        if (entries.count > 0) {
            [data writeToFile:[self cachePath] atomically:YES];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(entries, nil);
            });
        } else {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, @"Пустой или повреждённый catalog.json");
            });
        }
    }];
    [task resume];
}

@end
