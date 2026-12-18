#import "MintBoxArt.h"
#import <CoreGraphics/CoreGraphics.h>

@implementation MintBoxArt

+ (NSCache<NSString *, UIImage *> *)memCache {
    static NSCache *c = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [[NSCache alloc] init]; c.countLimit = 64; });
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

    UIColor *accent = [self colorFromHex:entry.accentHex fallback:[UIColor colorWithRed:0.22 green:1.0 blue:0.48 alpha:1.0]];
    [[UIColor colorWithRed:0.04 green:0.12 blue:0.07 alpha:1.0] setFill];
    CGContextFillRect(ctx, CGRectMake(0, 0, sz.width, sz.height));

    // Retro 90s CRT grid lines
    [[accent colorWithAlphaComponent:0.14] setStroke];
    CGContextSetLineWidth(ctx, 1.0);
    for (CGFloat p = 16; p < sz.width; p += 16) {
        CGContextMoveToPoint(ctx, p, 0); CGContextAddLineToPoint(ctx, p, sz.height);
        CGContextMoveToPoint(ctx, 0, p); CGContextAddLineToPoint(ctx, sz.width, p);
    }
    CGContextStrokePath(ctx);

    // Double retro bevel frame
    [[accent colorWithAlphaComponent:0.85] setStroke];
    CGContextSetLineWidth(ctx, 4.0);
    CGContextStrokeRect(ctx, CGRectMake(6, 6, sz.width - 12, sz.height - 12));

    // Monogram letters
    NSString *letters = @"MB";
    if (entry.name.length >= 2) {
        letters = [[entry.name substringToIndex:2] uppercaseString];
    } else if (entry.name.length == 1) {
        letters = [entry.name uppercaseString];
    }
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    NSDictionary *attrs = @{
        NSFontAttributeName : [UIFont fontWithName:@"Menlo-Bold" size:48.0] ?: [UIFont boldSystemFontOfSize:48.0],
        NSForegroundColorAttributeName : accent,
        NSParagraphStyleAttributeName : ps
    };
    [letters drawInRect:CGRectMake(0, 30, sz.width, 58) withAttributes:attrs];

    NSDictionary *subAttrs = @{
        NSFontAttributeName : [UIFont fontWithName:@"Menlo-Bold" size:13.0] ?: [UIFont boldSystemFontOfSize:13.0],
        NSForegroundColorAttributeName : [UIColor colorWithRed:0.72 green:1.0 blue:0.82 alpha:0.9],
        NSParagraphStyleAttributeName : ps
    };
    [(entry.categoryBadge ?: @"IPA") drawInRect:CGRectMake(8, 94, sz.width - 16, 20) withAttributes:subAttrs];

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

    // 2. Check disk cache for remote icons
    NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    NSString *diskPath = [(dirs.firstObject ?: NSTemporaryDirectory()) stringByAppendingPathComponent:
                          [NSString stringWithFormat:@"mb_ico_%@.png", key]];
    UIImage *diskImg = [UIImage imageWithContentsOfFile:diskPath];
    if (diskImg) {
        [cache setObject:diskImg forKey:key];
        return diskImg;
    }

    UIImage *fallback = [self retroFallbackIconForEntry:entry];

    // 3. Async fetch remote iconURL (for live-added catalog ports & apps!)
    if (entry.iconURL.length && completion) {
        NSURL *url = [NSURL URLWithString:entry.iconURL];
        if (url) {
            [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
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

+ (UIImage *)bannerForEntry:(MintBoxEntry *)entry icon:(nullable UIImage *)icon size:(CGSize)size {
    if (size.width < 40 || size.height < 40) size = CGSizeMake(280, 128);
    UIGraphicsBeginImageContextWithOptions(size, YES, [UIScreen mainScreen].scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    UIColor *accent = [self colorFromHex:entry.accentHex fallback:[UIColor colorWithRed:0.22 green:1.0 blue:0.48 alpha:1.0]];
    [[UIColor colorWithRed:0.03 green:0.09 blue:0.05 alpha:1.0] setFill];
    CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));

    // Perspective 90s retro wireframe horizon grid
    [[accent colorWithAlphaComponent:0.15] setStroke];
    CGContextSetLineWidth(ctx, 1.0);
    for (CGFloat y = 12; y < size.height; y += 14) {
        CGContextMoveToPoint(ctx, 0, y);
        CGContextAddLineToPoint(ctx, size.width, y);
    }
    for (CGFloat x = 16; x < size.width; x += 22) {
        CGContextMoveToPoint(ctx, x, 0);
        CGContextAddLineToPoint(ctx, x, size.height);
    }
    CGContextStrokePath(ctx);

    // Subtle phosphor glow circle behind icon
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    NSArray *colors = @[ (__bridge id)[accent colorWithAlphaComponent:0.32].CGColor,
                         (__bridge id)[accent colorWithAlphaComponent:0.0].CGColor ];
    CGFloat locs[2] = { 0.0, 1.0 };
    CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, locs);
    CGPoint center = CGPointMake(size.width * 0.5, size.height * 0.48);
    CGContextDrawRadialGradient(ctx, grad, center, 4.0, center, size.height * 0.72, 0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);

    // Subtle CRT scanlines
    [[UIColor colorWithWhite:0.0 alpha:0.20] setFill];
    for (CGFloat y = 0; y < size.height; y += 3.0) {
        CGContextFillRect(ctx, CGRectMake(0, y, size.width, 1.0));
    }

    // Inner retro bezel border
    [[accent colorWithAlphaComponent:0.55] setStroke];
    CGContextSetLineWidth(ctx, 1.5);
    CGContextStrokeRect(ctx, CGRectMake(2, 2, size.width - 4, size.height - 4));

    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}

@end
