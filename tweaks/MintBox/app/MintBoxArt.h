#import <UIKit/UIKit.h>
#import "MintBoxCatalog.h"

NS_ASSUME_NONNULL_BEGIN

@interface MintBoxArt : NSObject
+ (UIColor *)colorFromHex:(NSString *)hex fallback:(UIColor *)fallback;
+ (UIImage *)iconForEntry:(MintBoxEntry *)entry completion:(nullable void (^)(UIImage *image))completion;
+ (UIImage *)bannerForEntry:(MintBoxEntry *)entry icon:(nullable UIImage *)icon size:(CGSize)size;
@end

NS_ASSUME_NONNULL_END
