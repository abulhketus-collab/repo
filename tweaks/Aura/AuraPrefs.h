#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface AuraPrefs : NSObject

+ (instancetype)sharedPrefs;
+ (void)registerDefaults;

+ (BOOL)boolForKey:(NSString *)key defaultValue:(BOOL)def;
+ (NSInteger)integerForKey:(NSString *)key defaultValue:(NSInteger)def;

+ (void)postReloadNotification;

@property (nonatomic, assign, readonly) BOOL debugEnabled;

@end

NS_ASSUME_NONNULL_END
