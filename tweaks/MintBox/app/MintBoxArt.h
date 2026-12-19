#import <UIKit/UIKit.h>
#import "MintBoxCatalog.h"

NS_ASSUME_NONNULL_BEGIN

@interface MintBoxArt : NSObject
+ (UIColor *)colorFromHex:(NSString *)hex fallback:(UIColor *)fallback;
+ (UIImage *)iconForEntry:(MintBoxEntry *)entry completion:(nullable void (^)(UIImage *image))completion;
+ (UIImage *)bannerForEntry:(MintBoxEntry *)entry icon:(nullable UIImage *)icon size:(CGSize)size;
+ (void)screenshotURLsForEntry:(MintBoxEntry *)entry completion:(void (^)(NSArray<NSString *> *urls))completion;
+ (void)loadScreenshotFromURL:(NSString *)urlStr cacheKey:(NSString *)cacheKey completion:(void (^)(UIImage * _Nullable image))completion;
@end

NS_ASSUME_NONNULL_END
