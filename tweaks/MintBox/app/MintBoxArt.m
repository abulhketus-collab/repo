#import "MintBoxArt.h"
#import "MintBoxTLS.h"
#import <CoreGraphics/CoreGraphics.h>

@implementation MintBoxArt

+ (NSCache<NSString *, UIImage *> *)memCache {
    static NSCache *c = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [[NSCache alloc] init]; c.countLimit = 96; });
    return c;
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

+ (UIImage *)retroFallbackIconForEntry:(MintBoxEntry *)entry {
    CGSize sz = CGSizeMake(128.0, 128.0);
    UIGraphicsBeginImageContextWithOptions(sz, YES, 1.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();

    UIColor *accent = [self colorFromHex:entry.accentHex fallback:[UIColor colorWithRed:0.14 green:0.68 blue:0.39 alpha:1.0]];
    NSArray *bgColors = @[
        (__bridge id)[UIColor colorWithRed:0.97 green:1.00 blue:0.98 alpha:1.0].CGColor,
        (__bridge id)[UIColor colorWithRed:0.83 green:0.95 blue:0.87 alpha:1.0].CGColor
    ];
    CGGradientRef bgGrad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)bgColors, NULL);
    CGContextDrawLinearGradient(ctx, bgGrad, CGPointMake(0, 0), CGPointMake(0, sz.height), 0);
    CGGradientRelease(bgGrad);

    // Dreamy soapy glossy sheen across top half
    NSArray *sheenColors = @[
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.80].CGColor,
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.05].CGColor
    ];
    CGGradientRef sheen = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)sheenColors, NULL);
    CGContextDrawLinearGradient(ctx, sheen, CGPointMake(0, 0), CGPointMake(0, sz.height * 0.52), 0);
    CGGradientRelease(sheen);
    CGColorSpaceRelease(cs);

    // Soft retro pastel mint border
    [[accent colorWithAlphaComponent:0.55] setStroke];
    CGContextSetLineWidth(ctx, 4.0);
    CGContextStrokeRect(ctx, CGRectMake(4, 4, sz.width - 8, sz.height - 8));

    NSString *letters = @"MB";
    if (entry.name.length >= 2) letters = [[entry.name substringToIndex:2] uppercaseString];
    else if (entry.name.length == 1) letters = [entry.name uppercaseString];

    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    NSDictionary *attrs = @{
        NSFontAttributeName : [UIFont boldSystemFontOfSize:44.0],
        NSForegroundColorAttributeName : accent,
        NSParagraphStyleAttributeName : ps
    };
    [letters drawInRect:CGRectMake(0, 26, sz.width, 54) withAttributes:attrs];

    // Soft emerald pill tag at bottom
    [accent setFill];
    UIBezierPath *pill = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(14, 92, sz.width - 28, 24) cornerRadius:12];
    [pill fill];
    NSDictionary *subAttrs = @{
        NSFontAttributeName : [UIFont boldSystemFontOfSize:11.5],
        NSForegroundColorAttributeName : [UIColor whiteColor],
        NSParagraphStyleAttributeName : ps
    };
    [(entry.categoryBadge ?: @"IPA") drawInRect:CGRectMake(14, 97, sz.width - 28, 16) withAttributes:subAttrs];

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)iconForEntry:(MintBoxEntry *)entry completion:(nullable void (^)(UIImage *image))completion {
    if (!entry) return nil;
    NSCache *cache = [self memCache];
    NSString *key = entry.entryId ?: entry.name;
    UIImage *cached = [cache objectForKey:key];
    if (cached) return cached;

    // 1. Check bundled PNG asset inside MintBox.app
    if (entry.iconName.length) {
        NSString *p = [[NSBundle mainBundle] pathForResource:entry.iconName ofType:@"png"];
        if (p.length) {
            UIImage *local = [UIImage imageWithContentsOfFile:p];
            if (local) {
                [cache setObject:local forKey:key];
                return local;
            }
        }
    }

    // 2. Check disk cache
    NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *diskPath = [(dirs.firstObject ?: NSTemporaryDirectory()) stringByAppendingPathComponent:
                          [NSString stringWithFormat:@"mb2_ico_%@.png", key]];
    UIImage *diskImg = [UIImage imageWithContentsOfFile:diskPath];
    if (diskImg) {
        [cache setObject:diskImg forKey:key];
        return diskImg;
    }

    UIImage *fallback = [self retroFallbackIconForEntry:entry];

    // 3. Async fetch remote iconURL using iOS 10.3.3 legacy TLS delegate
    if (entry.iconURL.length && completion) {
        NSURL *url = [NSURL URLWithString:entry.iconURL];
        if (url) {
            NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
            cfg.timeoutIntervalForRequest = 12.0;
            NSURLSession *s = [NSURLSession sessionWithConfiguration:cfg
                                                            delegate:[MintBoxLegacyTLSDelegate shared]
                                                       delegateQueue:nil];
            [[s dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
                [s finishTasksAndInvalidate];
                if (data.length > 64) {
                    UIImage *remote = [UIImage imageWithData:data];
                    if (remote) {
                        [data writeToFile:diskPath atomically:YES];
                        [cache setObject:remote forKey:key];
                        dispatch_async(dispatch_get_main_queue(), ^{
                            completion(remote);
                        });
                    }
                }
            }] resume];
        }
    }
    return fallback;
}

// Soft soapy dreamy white-and-mint 90s/Y2K pastel banner with glowing orb & glossy sheen
+ (UIImage *)bannerForEntry:(MintBoxEntry *)entry icon:(nullable UIImage *)icon size:(CGSize)size {
    if (size.width < 40 || size.height < 40) size = CGSizeMake(280, 134);
    UIGraphicsBeginImageContextWithOptions(size, YES, [UIScreen mainScreen].scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();

    UIColor *accent = [self colorFromHex:entry.accentHex fallback:[UIColor colorWithRed:0.16 green:0.70 blue:0.42 alpha:1.0]];

    // Creamy white -> soft pastel mint gradient
    NSArray *bgColors = @[
        (__bridge id)[UIColor colorWithRed:0.98 green:1.00 blue:0.99 alpha:1.0].CGColor,
        (__bridge id)[UIColor colorWithRed:0.86 green:0.96 blue:0.90 alpha:1.0].CGColor,
        (__bridge id)[UIColor colorWithRed:0.75 green:0.92 blue:0.82 alpha:1.0].CGColor
    ];
    CGFloat bgLocs[3] = { 0.0, 0.55, 1.0 };
    CGGradientRef bgGrad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)bgColors, bgLocs);
    CGContextDrawLinearGradient(ctx, bgGrad, CGPointMake(0, 0), CGPointMake(size.width * 0.25, size.height), 0);
    CGGradientRelease(bgGrad);

    // Soft dreamy blurred mint radial clouds ("мыльный" 90s glow)
    NSArray *orb1 = @[ (__bridge id)[accent colorWithAlphaComponent:0.34].CGColor,
                       (__bridge id)[accent colorWithAlphaComponent:0.0].CGColor ];
    CGGradientRef g1 = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)orb1, NULL);
    CGContextDrawRadialGradient(ctx, g1, CGPointMake(size.width * 0.5, size.height * 0.50), 6,
                                CGPointMake(size.width * 0.5, size.height * 0.50), size.height * 0.85, 0);
    CGContextDrawRadialGradient(ctx, g1, CGPointMake(size.width * 0.16, size.height * 0.25), 2,
                                CGPointMake(size.width * 0.16, size.height * 0.25), size.height * 0.55, 0);
    CGGradientRelease(g1);

    // Subtle nostalgic 90s pastel graph lines
    [[accent colorWithAlphaComponent:0.10] setStroke];
    CGContextSetLineWidth(ctx, 1.0);
    for (CGFloat y = 16; y < size.height; y += 16) {
        CGContextMoveToPoint(ctx, 0, y); CGContextAddLineToPoint(ctx, size.width, y);
    }
    for (CGFloat x = 16; x < size.width; x += 20) {
        CGContextMoveToPoint(ctx, x, 0); CGContextAddLineToPoint(ctx, x, size.height);
    }
    CGContextStrokePath(ctx);

    // Curved soapy glossy top highlight (signature 90s/Y2K frosted glass bubble look)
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

@end
