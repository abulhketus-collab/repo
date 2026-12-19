#import "MintBoxArt.h"
#import "MintBoxTLS.h"
#import <CoreGraphics/CoreGraphics.h>

@implementation MintBoxArt

+ (NSCache<NSString *, UIImage *> *)memCache {
    static NSCache *c = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        c = [[NSCache alloc] init];
        c.countLimit = 140;
    });
    return c;
}

+ (NSURLSession *)iconSession {
    static NSURLSession *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.timeoutIntervalForRequest = 10.0;
        cfg.timeoutIntervalForResource = 16.0;
        cfg.HTTPMaximumConnectionsPerHost = 5;
        cfg.URLCache = nil;
        s = [NSURLSession sessionWithConfiguration:cfg
                                          delegate:[MintBoxLegacyTLSDelegate shared]
                                     delegateQueue:nil];
    });
    return s;
}

+ (NSMutableDictionary<NSString *, NSMutableArray *> *)inFlightMap {
    static NSMutableDictionary *d = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ d = [NSMutableDictionary dictionary]; });
    return d;
}

+ (NSMutableSet<NSString *> *)failedKeys {
    static NSMutableSet *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [NSMutableSet set]; });
    return s;
}

+ (UIColor *)colorFromHex:(NSString *)hex fallback:(UIColor *)fallback {
    if (![hex isKindOfClass:[NSString class]] || hex.length < 6) return fallback;
    NSString *clean = [[hex stringByReplacingOccurrencesOfString:@"#" withString:@""] uppercaseString];
    if (clean.length != 6) return fallback;
    unsigned int rgb = 0;
    if (![[NSScanner scannerWithString:clean] scanHexInt:&rgb]) return fallback;
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1.0];
}

+ (UIImage *)scaleSquareIcon:(UIImage *)img {
    if (!img) return nil;
    CGSize target = CGSizeMake(120.0, 120.0);
    UIGraphicsBeginImageContextWithOptions(target, YES, 1.0);
    [[UIColor whiteColor] setFill];
    UIRectFill(CGRectMake(0, 0, target.width, target.height));
    [img drawInRect:CGRectMake(0, 0, target.width, target.height)];
    UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return scaled ?: img;
}

// Clean, subtle minimal placeholder shown briefly while the real original icon loads
+ (UIImage *)retroFallbackIconForEntry:(MintBoxEntry *)entry {
    CGSize sz = CGSizeMake(120.0, 120.0);
    UIGraphicsBeginImageContextWithOptions(sz, YES, 1.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();

    UIColor *accent = [self colorFromHex:entry.accentHex fallback:[UIColor colorWithRed:0.14 green:0.66 blue:0.38 alpha:1.0]];
    NSArray *bgColors = @[
        (__bridge id)[UIColor colorWithRed:0.96 green:0.99 blue:0.97 alpha:1.0].CGColor,
        (__bridge id)[UIColor colorWithRed:0.86 green:0.95 blue:0.90 alpha:1.0].CGColor
    ];
    CGGradientRef bgGrad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)bgColors, NULL);
    CGContextDrawLinearGradient(ctx, bgGrad, CGPointMake(0, 0), CGPointMake(0, sz.height), 0);
    CGGradientRelease(bgGrad);
    CGColorSpaceRelease(cs);

    NSString *letters = @"APP";
    NSArray<NSString *> *words = [[entry.name ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] componentsSeparatedByString:@" "];
    NSMutableArray<NSString *> *nonEmpty = [NSMutableArray array];
    for (NSString *w in words) { if (w.length > 0) [nonEmpty addObject:w]; }
    if (nonEmpty.count >= 2) {
        letters = [[NSString stringWithFormat:@"%@%@", [nonEmpty[0] substringToIndex:1], [nonEmpty[1] substringToIndex:1]] uppercaseString];
    } else if (entry.name.length >= 2) {
        letters = [[entry.name substringToIndex:2] uppercaseString];
    } else if (entry.name.length == 1) {
        letters = [entry.name uppercaseString];
    }

    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    NSDictionary *attrs = @{
        NSFontAttributeName : [UIFont boldSystemFontOfSize:34.0],
        NSForegroundColorAttributeName : accent,
        NSParagraphStyleAttributeName : ps
    };
    [letters drawInRect:CGRectMake(0, 38, sz.width, 44) withAttributes:attrs];

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (NSString *)diskPathForKey:(NSString *)key {
    NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *base = dirs.firstObject ?: NSTemporaryDirectory();
    NSString *safe = [[key componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@"_"];
    if (!safe.length) safe = @"icon";
    return [base stringByAppendingPathComponent:[NSString stringWithFormat:@"mb4_ico_%@.jpg", safe]];
}

+ (NSString *)cleanSearchTermForName:(NSString *)name {
    if (!name.length) return @"";
    NSString *s = name;
    NSRange paren = [s rangeOfString:@"("];
    if (paren.location != NSNotFound && paren.location > 2) {
        s = [s substringToIndex:paren.location];
    }
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (void)finishKey:(NSString *)key image:(nullable UIImage *)img diskPath:(NSString *)diskPath {
    if (img) {
        UIImage *scaled = [self scaleSquareIcon:img];
        if (scaled) {
            [[self memCache] setObject:scaled forKey:key];
            NSData *jpg = UIImageJPEGRepresentation(scaled, 0.85);
            if (jpg.length > 100) [jpg writeToFile:diskPath atomically:YES];
            img = scaled;
        }
    }
    NSArray *cbs = nil;
    @synchronized ([self inFlightMap]) {
        cbs = [[self inFlightMap][key] copy];
        [[self inFlightMap] removeObjectForKey:key];
        if (!img) [[self failedKeys] addObject:key];
    }
    if (img && cbs.count > 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (void (^block)(UIImage *) in cbs) block(img);
        });
    }
}

+ (void)tryITunesSearchFallbackForEntry:(MintBoxEntry *)entry key:(NSString *)key diskPath:(NSString *)diskPath {
    NSString *term = [self cleanSearchTermForName:entry.name];
    if (term.length < 2) {
        [self finishKey:key image:nil diskPath:diskPath];
        return;
    }
    NSString *enc = [term stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://itunes.apple.com/search?term=%@&entity=software&limit=1", enc]];
    if (!u) { [self finishKey:key image:nil diskPath:diskPath]; return; }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 14_0 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
    [[[self iconSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSString *artURL = nil;
        if (!err && data.length > 40) {
            NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSArray *res = [j isKindOfClass:[NSDictionary class]] ? j[@"results"] : nil;
            if ([res isKindOfClass:[NSArray class]] && res.count > 0) {
                NSDictionary *first = res[0];
                artURL = first[@"artworkUrl100"] ?: first[@"artworkUrl60"];
            }
        }
        if ([artURL isKindOfClass:[NSString class]] && artURL.length > 10) {
            NSMutableURLRequest *ireq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:artURL]];
            [ireq setValue:@"Mozilla/5.0" forHTTPHeaderField:@"User-Agent"];
            [[[self iconSession] dataTaskWithRequest:ireq completionHandler:^(NSData *idata, NSURLResponse *iresp, NSError *ierr) {
                UIImage *img = (!ierr && idata.length > 100) ? [UIImage imageWithData:idata] : nil;
                [self finishKey:key image:img diskPath:diskPath];
            }] resume];
        } else {
            [self finishKey:key image:nil diskPath:diskPath];
        }
    }] resume];
}

+ (UIImage *)iconForEntry:(MintBoxEntry *)entry completion:(nullable void (^)(UIImage *image))completion {
    if (!entry) return nil;
    NSCache *cache = [self memCache];
    NSString *key = entry.entryId ?: entry.name;

    // 1. Memory cache (instant 0ms)
    UIImage *cached = [cache objectForKey:key];
    if (cached) return cached;

    // 2. Disk cache (real previously downloaded App Store / iTunesArtwork icon)
    NSString *diskPath = [self diskPathForKey:key];
    UIImage *diskImg = [UIImage imageWithContentsOfFile:diskPath];
    if (diskImg) {
        [cache setObject:diskImg forKey:key];
        return diskImg;
    }

    // Determine temporary placeholder while real icon fetches (or fallback for original homebrew games)
    UIImage *placeholder = nil;
    if (entry.iconName.length) {
        NSString *p = [[NSBundle mainBundle] pathForResource:entry.iconName ofType:@"png"];
        if (p.length) placeholder = [UIImage imageWithContentsOfFile:p];
    }
    if (!placeholder) {
        placeholder = [self retroFallbackIconForEntry:entry];
    }

    // 3. Always prioritize REAL iconURL (Apple mzstatic / archive.org iTunesArtwork) + auto iTunes Search fallback!
    BOOL shouldFetchRemote = (entry.iconURL.length > 0) || (entry.iconName.length == 0);
    if (shouldFetchRemote && completion) {
        BOOL alreadyFailed = NO;
        BOOL alreadyInFlight = NO;
        @synchronized ([self inFlightMap]) {
            alreadyFailed = [[self failedKeys] containsObject:key];
            if (!alreadyFailed) {
                NSMutableArray *list = [self inFlightMap][key];
                if (list) {
                    [list addObject:[completion copy]];
                    alreadyInFlight = YES;
                } else {
                    [self inFlightMap][key] = [NSMutableArray arrayWithObject:[completion copy]];
                }
            }
        }
        if (!alreadyFailed && !alreadyInFlight) {
            if (entry.iconURL.length > 0) {
                NSURL *url = [NSURL URLWithString:entry.iconURL];
                if (url) {
                    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
                    [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 14_0 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
                    [[[self iconSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
                        NSHTTPURLResponse *hr = [resp isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)resp : nil;
                        UIImage *remote = (!err && data.length > 100 && (!hr || (hr.statusCode >= 200 && hr.statusCode < 300)))
                            ? [UIImage imageWithData:data] : nil;
                        if (remote) {
                            [self finishKey:key image:remote diskPath:diskPath];
                        } else {
                            // Automatic live iTunes App Store search fallback if archive iTunesArtwork was absent!
                            [self tryITunesSearchFallbackForEntry:entry key:key diskPath:diskPath];
                        }
                    }] resume];
                } else {
                    [self tryITunesSearchFallbackForEntry:entry key:key diskPath:diskPath];
                }
            } else {
                [self tryITunesSearchFallbackForEntry:entry key:key diskPath:diskPath];
            }
        }
    }
    return placeholder;
}

// Soft soapy dreamy white-and-mint 90s/Y2K pastel banner with glowing orb & glossy sheen
+ (UIImage *)bannerForEntry:(MintBoxEntry *)entry icon:(nullable UIImage *)icon size:(CGSize)size {
    if (size.width < 40 || size.height < 40) size = CGSizeMake(280, 134);
    UIGraphicsBeginImageContextWithOptions(size, YES, [UIScreen mainScreen].scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();

    UIColor *accent = [self colorFromHex:entry.accentHex fallback:[UIColor colorWithRed:0.16 green:0.70 blue:0.42 alpha:1.0]];

    NSArray *bgColors = @[
        (__bridge id)[UIColor colorWithRed:0.98 green:1.00 blue:0.99 alpha:1.0].CGColor,
        (__bridge id)[UIColor colorWithRed:0.86 green:0.96 blue:0.90 alpha:1.0].CGColor,
        (__bridge id)[UIColor colorWithRed:0.75 green:0.92 blue:0.82 alpha:1.0].CGColor
    ];
    CGFloat bgLocs[3] = { 0.0, 0.55, 1.0 };
    CGGradientRef bgGrad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)bgColors, bgLocs);
    CGContextDrawLinearGradient(ctx, bgGrad, CGPointMake(0, 0), CGPointMake(size.width * 0.25, size.height), 0);
    CGGradientRelease(bgGrad);

    NSArray *orb1 = @[ (__bridge id)[accent colorWithAlphaComponent:0.30].CGColor,
                       (__bridge id)[accent colorWithAlphaComponent:0.0].CGColor ];
    CGGradientRef g1 = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)orb1, NULL);
    CGContextDrawRadialGradient(ctx, g1, CGPointMake(size.width * 0.5, size.height * 0.50), 6,
                                CGPointMake(size.width * 0.5, size.height * 0.50), size.height * 0.85, 0);
    CGContextDrawRadialGradient(ctx, g1, CGPointMake(size.width * 0.16, size.height * 0.25), 2,
                                CGPointMake(size.width * 0.16, size.height * 0.25), size.height * 0.55, 0);
    CGGradientRelease(g1);

    [[accent colorWithAlphaComponent:0.10] setStroke];
    CGContextSetLineWidth(ctx, 1.0);
    for (CGFloat y = 16; y < size.height; y += 16) {
        CGContextMoveToPoint(ctx, 0, y); CGContextAddLineToPoint(ctx, size.width, y);
    }
    for (CGFloat x = 16; x < size.width; x += 20) {
        CGContextMoveToPoint(ctx, x, 0); CGContextAddLineToPoint(ctx, x, size.height);
    }
    CGContextStrokePath(ctx);

    CGContextSaveGState(ctx);
    UIBezierPath *gloss = [UIBezierPath bezierPath];
    [gloss moveToPoint:CGPointMake(0, 0)];
    [gloss addLineToPoint:CGPointMake(size.width, 0)];
    [gloss addLineToPoint:CGPointMake(size.width, size.height * 0.44)];
    [gloss addQuadCurveToPoint:CGPointMake(0, size.height * 0.44)
                  controlPoint:CGPointMake(size.width * 0.5, size.height * 0.56)];
    [gloss closePath];
    [gloss addClip];
    NSArray *sheen = @[
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.65].CGColor,
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.10].CGColor
    ];
    CGGradientRef sg = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)sheen, NULL);
    CGContextDrawLinearGradient(ctx, sg, CGPointMake(0, 0), CGPointMake(0, size.height * 0.52), 0);
    CGGradientRelease(sg);
    CGContextRestoreGState(ctx);
    CGColorSpaceRelease(cs);

    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}

#pragma mark - Real Gameplay & App Screenshots (Catalog + Live iTunes Discovery + Bounded Cache)

+ (NSCache<NSString *, UIImage *> *)shotMemCache {
    static NSCache *c = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        c = [[NSCache alloc] init];
        c.countLimit = 24;
    });
    return c;
}

+ (NSString *)safeFileToken:(NSString *)raw {
    NSString *safe = [[raw componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]] componentsJoinedByString:@"_"];
    if (safe.length > 60) safe = [safe substringToIndex:60];
    return safe.length ? safe : @"shot";
}

+ (NSString *)shotDiskPathForKey:(NSString *)key {
    NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *base = dirs.firstObject ?: NSTemporaryDirectory();
    return [base stringByAppendingPathComponent:[NSString stringWithFormat:@"mb_shot_%@.jpg", [self safeFileToken:key]]];
}

+ (NSString *)shotURLsDiskPathForEntryId:(NSString *)entryId {
    NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *base = dirs.firstObject ?: NSTemporaryDirectory();
    return [base stringByAppendingPathComponent:[NSString stringWithFormat:@"mb_shoturls_%@.json", [self safeFileToken:entryId]]];
}

+ (UIImage *)downscaleScreenshot:(UIImage *)img {
    if (!img) return nil;
    CGFloat w = img.size.width * img.scale;
    CGFloat h = img.size.height * img.scale;
    CGFloat maxSide = 540.0;
    if (w <= maxSide && h <= maxSide) return img;
    CGFloat ratio = maxSide / MAX(w, h);
    CGSize target = CGSizeMake(floor(w * ratio), floor(h * ratio));
    if (target.width < 20 || target.height < 20) return img;
    UIGraphicsBeginImageContextWithOptions(target, YES, 1.0);
    [[UIColor whiteColor] setFill];
    UIRectFill(CGRectMake(0, 0, target.width, target.height));
    [img drawInRect:CGRectMake(0, 0, target.width, target.height)];
    UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return scaled ?: img;
}

+ (NSArray<NSString *> *)extractShotsFromITunesResult:(NSDictionary *)item {
    if (![item isKindOfClass:[NSDictionary class]]) return @[];
    NSArray *raw = item[@"screenshotUrls"];
    if (![raw isKindOfClass:[NSArray class]] || raw.count == 0) {
        raw = item[@"ipadScreenshotUrls"];
    }
    if (![raw isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (id u in raw) {
        if ([u isKindOfClass:[NSString class]] && ([(NSString *)u hasPrefix:@"http://"] || [(NSString *)u hasPrefix:@"https://"])) {
            [out addObject:u];
            if (out.count >= 5) break;
        }
    }
    return [out copy];
}

+ (NSArray<NSString *> *)pickBestMatchingShotsFromResults:(NSArray *)results targetName:(NSString *)targetName {
    if (![results isKindOfClass:[NSArray class]] || results.count == 0) return @[];
    NSString *cleanTarget = [[self cleanSearchTermForName:targetName] lowercaseString];
    NSArray<NSString *> *tokens = [cleanTarget componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]];
    NSMutableArray<NSString *> *goodTokens = [NSMutableArray array];
    for (NSString *t in tokens) { if (t.length >= 3) [goodTokens addObject:t]; }

    NSDictionary *bestItem = nil;
    NSInteger bestScore = -1;
    for (id raw in results) {
        if (![raw isKindOfClass:[NSDictionary class]]) continue;
        NSArray *shots = [self extractShotsFromITunesResult:raw];
        if (shots.count == 0) continue;
        NSString *track = [([raw[@"trackName"] isKindOfClass:[NSString class]] ? raw[@"trackName"] : @"") lowercaseString];
        NSInteger score = 0;
        if ([track isEqualToString:cleanTarget]) score += 100;
        else if (cleanTarget.length >= 4 && [track hasPrefix:cleanTarget]) score += 50;
        else if (cleanTarget.length >= 4 && [track rangeOfString:cleanTarget].location != NSNotFound) score += 30;
        for (NSString *tok in goodTokens) {
            if ([track rangeOfString:tok].location != NSNotFound) score += 10;
        }
        if (score > bestScore) {
            bestScore = score;
            bestItem = raw;
        }
    }
    // Require at least one real token/name match so we never show unrelated clone screenshots
    if (bestItem && bestScore >= 10) {
        return [self extractShotsFromITunesResult:bestItem];
    }
    return @[];
}

+ (void)screenshotURLsForEntry:(MintBoxEntry *)entry completion:(void (^)(NSArray<NSString *> *urls))completion {
    if (!completion) return;
    if (!entry) { completion(@[]); return; }

    // 1. Pre-enriched screenshots already in catalog.json (instant 0ms!)
    if (entry.screenshotURLs.count > 0) {
        completion(entry.screenshotURLs);
        return;
    }

    // 2. Check cached discovered screenshot URLs on disk
    NSString *key = entry.entryId ?: entry.name;
    NSString *urlCachePath = [self shotURLsDiskPathForEntryId:key];
    NSData *cachedData = [NSData dataWithContentsOfFile:urlCachePath];
    if (cachedData.length > 0) {
        id parsed = [NSJSONSerialization JSONObjectWithData:cachedData options:0 error:nil];
        if ([parsed isKindOfClass:[NSArray class]]) {
            completion((NSArray<NSString *> *)parsed);
            return;
        }
    }

    // 3. Live on-device discovery via Apple iTunes API (bundleId lookup -> smart name search)
    void (^finishURLs)(NSArray<NSString *> *) = ^(NSArray<NSString *> *found) {
        NSArray<NSString *> *safe = found ?: @[];
        NSData *j = [NSJSONSerialization dataWithJSONObject:safe options:0 error:nil];
        if (j) [j writeToFile:urlCachePath atomically:YES];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(safe);
        });
    };

    void (^searchByName)(void) = ^{
        NSString *term = [self cleanSearchTermForName:entry.name];
        if (term.length < 2) { finishURLs(@[]); return; }
        NSString *enc = [term stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
        NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"https://itunes.apple.com/search?term=%@&entity=software&country=us&limit=5", enc]];
        if (!u) { finishURLs(@[]); return; }
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
        [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 14_0 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
        [[[self iconSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            if (!err && data.length > 40) {
                NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                NSArray *res = [j isKindOfClass:[NSDictionary class]] ? j[@"results"] : nil;
                NSArray<NSString *> *matched = [self pickBestMatchingShotsFromResults:res targetName:entry.name];
                finishURLs(matched);
            } else {
                finishURLs(@[]);
            }
        }] resume];
    };

    NSString *bid = entry.bundleId ?: @"";
    BOOL realBid = bid.length > 3 &&
                   ![bid hasPrefix:@"com.cocxace."] &&
                   ![bid hasPrefix:@"com.arc."] &&
                   ![bid hasPrefix:@"com.legacy."] &&
                   ![bid hasPrefix:@"com.archive."];
    if (realBid) {
        NSString *encBid = [bid stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
        NSURL *lu = [NSURL URLWithString:[NSString stringWithFormat:@"https://itunes.apple.com/lookup?bundleId=%@&country=us", encBid]];
        if (lu) {
            NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:lu];
            [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 14_0 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
            [[[self iconSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
                if (!err && data.length > 40) {
                    NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                    NSArray *res = [j isKindOfClass:[NSDictionary class]] ? j[@"results"] : nil;
                    if ([res isKindOfClass:[NSArray class]] && res.count > 0) {
                        NSArray<NSString *> *shots = [self extractShotsFromITunesResult:res[0]];
                        if (shots.count > 0) {
                            finishURLs(shots);
                            return;
                        }
                    }
                }
                searchByName();
            }] resume];
            return;
        }
    }
    searchByName();
}

+ (void)loadScreenshotFromURL:(NSString *)urlStr cacheKey:(NSString *)cacheKey completion:(void (^)(UIImage * _Nullable image))completion {
    if (!completion) return;
    if (!urlStr.length) { completion(nil); return; }

    NSString *key = cacheKey.length ? cacheKey : urlStr;
    UIImage *mem = [[self shotMemCache] objectForKey:key];
    if (mem) {
        completion(mem);
        return;
    }

    NSString *diskPath = [self shotDiskPathForKey:key];
    UIImage *diskImg = [UIImage imageWithContentsOfFile:diskPath];
    if (diskImg) {
        [[self shotMemCache] setObject:diskImg forKey:key];
        completion(diskImg);
        return;
    }

    NSURL *u = [NSURL URLWithString:urlStr];
    if (!u) { completion(nil); return; }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 15_6 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
    [[[self iconSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSHTTPURLResponse *hr = [resp isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)resp : nil;
        UIImage *img = (!err && data.length > 200 && (!hr || (hr.statusCode >= 200 && hr.statusCode < 300)))
            ? [UIImage imageWithData:data] : nil;
        if (img) {
            UIImage *scaled = [self downscaleScreenshot:img];
            if (scaled) {
                [[self shotMemCache] setObject:scaled forKey:key];
                NSData *jpg = UIImageJPEGRepresentation(scaled, 0.82);
                if (jpg.length > 200) [jpg writeToFile:diskPath atomically:YES];
                img = scaled;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(img);
        });
    }] resume];
}

@end
