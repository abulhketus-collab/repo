#import "MintBoxCatalog.h"
#import "MintBoxTLS.h"
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/message.h>
#import <time.h>

static NSString * const kMintBoxDefaultCatalogURL = @"https://abulhketus-collab.github.io/repo/store/catalog.json";
static NSString * const kMintBoxCacheFile = @"mintbox_catalog_cache_v10.json";
static NSString * const kMintBoxMZPrefix  = @"https://is1-ssl.mzstatic.com/image/thumb/";

static NSString *MBStr(NSDictionary *d, NSString *k, NSString *def) {
    id v = d[k];
    if ([v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0) return (NSString *)v;
    return def;
}

static NSInteger MBVersionWeight(NSString *ver) {
    if (!ver.length) return 0;
    NSArray<NSString *> *parts = [ver componentsSeparatedByString:@"."];
    NSInteger major = (parts.count > 0) ? [parts[0] integerValue] : 0;
    NSInteger minor = (parts.count > 1) ? [parts[1] integerValue] : 0;
    NSInteger patch = (parts.count > 2) ? [parts[2] integerValue] : 0;
    return major * 10000 + minor * 100 + patch;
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
    e.arch = MBStr(dict, @"arch", @"arm64/armv7");
    e.sizeText = MBStr(dict, @"size", @"? MB");
    e.developer = MBStr(dict, @"developer", @"Open Source");
    e.bundleId = MBStr(dict, @"bundleId", @"");
    e.ipaURL = ipaURL;
    e.iconName = MBStr(dict, @"iconName", @"");
    e.iconURL = MBStr(dict, @"iconURL", @"");
    if (!e.iconURL.length && !e.iconName.length && [e.ipaURL rangeOfString:@"archive.org/download/"].location != NSNotFound) {
        e.iconURL = [e.ipaURL stringByAppendingString:@"/iTunesArtwork"];
    }
    id rawShots = dict[@"shots"];
    if ([rawShots isKindOfClass:[NSArray class]] && [(NSArray *)rawShots count] > 0) {
        NSMutableArray<NSString *> *expanded = [NSMutableArray arrayWithCapacity:[(NSArray *)rawShots count]];
        for (id item in (NSArray *)rawShots) {
            if (![item isKindOfClass:[NSString class]]) continue;
            NSString *s = (NSString *)item;
            if ([s hasPrefix:@"mz:"]) {
                s = [kMintBoxMZPrefix stringByAppendingString:[s substringFromIndex:3]];
            }
            if ([s hasPrefix:@"http://"] || [s hasPrefix:@"https://"]) {
                [expanded addObject:s];
            }
        }
        e.screenshotURLs = [expanded copy];
    } else {
        e.screenshotURLs = @[];
    }
    e.accentHex = MBStr(dict, @"accentHex", @"#22B564");
    id portFlag = dict[@"isModernPort"];
    e.isModernPort = [portFlag respondsToSelector:@selector(boolValue)] ? [portFlag boolValue] : NO;
    e.portNote = MBStr(dict, @"portNote", @"");
    e.searchBlob = [[NSString stringWithFormat:@"%@ %@ %@ %@ %@", e.name, e.subtitle, e.developer, e.categoryBadge, e.bundleId] lowercaseString];
    double szVal = [e.sizeText doubleValue];
    if ([e.sizeText rangeOfString:@"KB" options:NSCaseInsensitiveSearch].location != NSNotFound) szVal /= 1024.0;
    else if ([e.sizeText rangeOfString:@"GB" options:NSCaseInsensitiveSearch].location != NSNotFound) szVal *= 1024.0;
    e.sizeMB = szVal;
    e.compatibleCached = [MintBoxCatalog isMinOSCompatibleWithDevice:e.minIOS];
    return e;
}

- (BOOL)isCompatibleWithCurrentIOS {
    return self.compatibleCached;
}

@end

@implementation MintBoxCatalog

+ (BOOL)isMinOSCompatibleWithDevice:(NSString *)minOS {
    if (!minOS.length) return YES;
    static NSInteger devWeight = 0;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *devVer = [[UIDevice currentDevice] systemVersion] ?: @"10.3.3";
        devWeight = MBVersionWeight(devVer);
    });
    return MBVersionWeight(minOS) <= devWeight;
}

+ (uint64_t)deviceFreeDiskBytes {
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfFileSystemForPath:NSHomeDirectory() error:NULL];
    id val = attrs[NSFileSystemFreeSize];
    return [val respondsToSelector:@selector(unsignedLongLongValue)] ? [val unsignedLongLongValue] : 0ULL;
}

+ (uint64_t)deviceTotalDiskBytes {
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfFileSystemForPath:NSHomeDirectory() error:NULL];
    id val = attrs[NSFileSystemSize];
    return [val respondsToSelector:@selector(unsignedLongLongValue)] ? [val unsignedLongLongValue] : 0ULL;
}

+ (uint64_t)folderBytesAtPath:(NSString *)dirPath skipPrefix:(nullable NSString *)skipPrefix {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:dirPath error:NULL];
    uint64_t total = 0;
    for (NSString *fn in items) {
        if (skipPrefix.length && [fn hasPrefix:skipPrefix]) continue;
        NSString *full = [dirPath stringByAppendingPathComponent:fn];
        NSDictionary *a = [fm attributesOfItemAtPath:full error:NULL];
        if ([a[NSFileType] isEqualToString:NSFileTypeRegular]) {
            total += [a[NSFileSize] unsignedLongLongValue];
        }
    }
    return total;
}

+ (uint64_t)mintBoxCacheBytes {
    NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *cDir = dirs.firstObject ?: NSTemporaryDirectory();
    uint64_t sum = [self folderBytesAtPath:cDir skipPrefix:@"mintbox_catalog_cache_"];
    sum += [self folderBytesAtPath:NSTemporaryDirectory() skipPrefix:nil];
    return sum;
}

+ (void)clearMintBoxCache {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *cDir = dirs.firstObject ?: NSTemporaryDirectory();
    for (NSString *fn in [fm contentsOfDirectoryAtPath:cDir error:NULL]) {
        if ([fn hasPrefix:@"mintbox_catalog_cache_"]) continue;
        if ([fn hasPrefix:@"mb"] || [fn hasSuffix:@".ipa"] || [fn hasSuffix:@".jpg"] || [fn hasSuffix:@".png"]) {
            [fm removeItemAtPath:[cDir stringByAppendingPathComponent:fn] error:NULL];
        }
    }
    NSString *tmp = NSTemporaryDirectory();
    for (NSString *fn in [fm contentsOfDirectoryAtPath:tmp error:NULL]) {
        if ([fn hasSuffix:@".ipa"] || [fn hasPrefix:@"mb"] || [fn hasPrefix:@"mintbox"]) {
            [fm removeItemAtPath:[tmp stringByAppendingPathComponent:fn] error:NULL];
        }
    }
}

+ (NSString *)formatBytes:(uint64_t)bytes {
    double mb = (double)bytes / (1024.0 * 1024.0);
    if (mb >= 1024.0) {
        return [NSString stringWithFormat:@"%.2f ГБ", mb / 1024.0];
    } else if (mb >= 10.0) {
        return [NSString stringWithFormat:@"%.0f МБ", mb];
    } else if (mb >= 0.1) {
        return [NSString stringWithFormat:@"%.1f МБ", mb];
    } else {
        return [NSString stringWithFormat:@"%llu КБ", (unsigned long long)(bytes / 1024ULL)];
    }
}

+ (double)estimatedInstallMBForEntry:(MintBoxEntry *)entry {
    if (!entry || entry.sizeMB <= 0.0) return 0.0;
    return MAX(entry.sizeMB * 2.1, entry.sizeMB + 6.0);
}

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

+ (NSDictionary<NSString *, NSString *> *)installedAppsVersionMap {
    NSMutableDictionary<NSString *, NSString *> *map = [NSMutableDictionary dictionary];
    @try {
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        if (wsCls && [wsCls respondsToSelector:@selector(defaultWorkspace)]) {
            id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
            SEL allSel = NSSelectorFromString(@"allInstalledApplications");
            if (ws && [ws respondsToSelector:allSel]) {
                NSArray *apps = ((id (*)(id, SEL))objc_msgSend)(ws, allSel);
                SEL bidSel = NSSelectorFromString(@"applicationIdentifier");
                SEL verSel = NSSelectorFromString(@"shortVersionString");
                SEL bvSel  = NSSelectorFromString(@"bundleVersion");
                for (id proxy in apps) {
                    NSString *bid = [proxy respondsToSelector:bidSel] ? ((id (*)(id, SEL))objc_msgSend)(proxy, bidSel) : nil;
                    if (![bid isKindOfClass:[NSString class]] || !bid.length) continue;
                    NSString *ver = [proxy respondsToSelector:verSel] ? ((id (*)(id, SEL))objc_msgSend)(proxy, verSel) : nil;
                    if (![ver isKindOfClass:[NSString class]] || !ver.length) {
                        ver = [proxy respondsToSelector:bvSel] ? ((id (*)(id, SEL))objc_msgSend)(proxy, bvSel) : @"";
                    }
                    map[bid] = [ver isKindOfClass:[NSString class]] ? ver : @"";
                }
            }
        }
    } @catch (NSException *e) {}

    // Also include MintBox Direct Jailbreak installs in /Applications
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *dirApps = [fm contentsOfDirectoryAtPath:@"/Applications" error:NULL];
    for (NSString *a in dirApps) {
        if (![a hasSuffix:@".app"]) continue;
        NSString *appPath = [@"/Applications" stringByAppendingPathComponent:a];
        NSString *marker = [appPath stringByAppendingPathComponent:@".mintbox_installed"];
        if ([fm fileExistsAtPath:marker]) {
            NSString *bid = [[NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:NULL]
                             stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (bid.length) {
                NSDictionary *pl = [NSDictionary dictionaryWithContentsOfFile:[appPath stringByAppendingPathComponent:@"Info.plist"]];
                NSString *ver = [pl[@"CFBundleShortVersionString"] isKindOfClass:[NSString class]] ? pl[@"CFBundleShortVersionString"] : @"";
                map[bid] = ver ?: @"";
            }
        }
    }
    return [map copy];
}

+ (BOOL)isVersion:(NSString *)catalogVer newerThan:(NSString *)installedVer {
    if (!catalogVer.length || !installedVer.length) return NO;
    NSInteger wCat = MBVersionWeight(catalogVer);
    NSInteger wIns = MBVersionWeight(installedVer);
    return (wCat > 0 && wIns > 0 && wCat > wIns);
}

+ (BOOL)isAppInstalledWithBundleId:(NSString *)bundleId {
    if (!bundleId.length) return NO;
    @try {
        Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
        if (wsCls && [wsCls respondsToSelector:@selector(defaultWorkspace)]) {
            id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
            SEL checkSel = NSSelectorFromString(@"applicationIsInstalled:");
            if (ws && [ws respondsToSelector:checkSel]) {
                if (((BOOL (*)(id, SEL, id))objc_msgSend)(ws, checkSel, bundleId)) return YES;
            }
        }
    } @catch (NSException *e) {}
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *apps = [fm contentsOfDirectoryAtPath:@"/Applications" error:NULL];
    for (NSString *a in apps) {
        if (![a hasSuffix:@".app"]) continue;
        NSString *marker = [[@"/Applications" stringByAppendingPathComponent:a] stringByAppendingPathComponent:@".mintbox_installed"];
        if ([fm fileExistsAtPath:marker]) {
            NSString *val = [[NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:NULL]
                             stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([val isEqualToString:bundleId]) return YES;
        }
    }
    return NO;
}

+ (NSString *)catalogURLString {
    CFTypeRef raw = CFPreferencesCopyAppValue(CFSTR("catalogURL"), CFSTR("com.cocxace.mintbox"));
    if (raw) {
        if (CFGetTypeID(raw) == CFStringGetTypeID()) {
            NSString *s = [(__bridge_transfer NSString *)raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([s hasPrefix:@"http://"] || [s hasPrefix:@"https://"]) return s;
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
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (!json) return @[];
    NSArray *items = [json isKindOfClass:[NSDictionary class]] ? ((NSDictionary *)json)[@"apps"]
                   : ([json isKindOfClass:[NSArray class]] ? (NSArray *)json : nil);
    if (![items isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray<MintBoxEntry *> *out = [NSMutableArray arrayWithCapacity:items.count];
    for (id raw in items) {
        MintBoxEntry *entry = [MintBoxEntry entryFromDictionary:raw];
        if (entry) [out addObject:entry];
    }
    return [out copy];
}

+ (NSArray<MintBoxEntry *> *)loadLocalCatalog {
    // Parse only ONE file (avoid double-parsing 4500+ entries on iPhone 5s!)
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bundledPath = [[NSBundle mainBundle] pathForResource:@"catalog" ofType:@"json"];
    NSString *cPath = [self cachePath];
    unsigned long long bSz = [[fm attributesOfItemAtPath:bundledPath error:NULL][NSFileSize] unsignedLongLongValue];
    unsigned long long cSz = [[fm attributesOfItemAtPath:cPath error:NULL][NSFileSize] unsignedLongLongValue];
    if (cSz > 0 && cSz >= bSz) {
        NSArray<MintBoxEntry *> *cached = [self parseCatalogData:[NSData dataWithContentsOfFile:cPath options:NSDataReadingMappedIfSafe error:NULL]];
        if (cached.count > 0) return cached;
    }
    if (bundledPath.length) {
        NSArray<MintBoxEntry *> *bundled = [self parseCatalogData:[NSData dataWithContentsOfFile:bundledPath options:NSDataReadingMappedIfSafe error:NULL]];
        if (bundled.count > 0) return bundled;
    }
    return @[];
}

+ (void)loadLocalCatalogAsync:(void (^)(NSArray<MintBoxEntry *> *entries))completion {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSArray<MintBoxEntry *> *entries = [self loadLocalCatalog];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(entries);
        });
    });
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
    cfg.timeoutIntervalForRequest = 18.0;
    cfg.timeoutIntervalForResource = 45.0;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg
                                                          delegate:[MintBoxLegacyTLSDelegate shared]
                                                     delegateQueue:nil];

    NSURLSessionDataTask *task = [session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [session finishTasksAndInvalidate];
        if (error || !data.length) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(nil, error.localizedDescription ?: @"Нет ответа");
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
                if (completion) completion(nil, @"Некорректный catalog.json");
            });
        }
    }];
    [task resume];
}

@end
