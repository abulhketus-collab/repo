#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^MintBoxProgressBlock)(float progress, int64_t writtenBytes, int64_t totalBytes, NSString *statusLine);
typedef void (^MintBoxCompleteBlock)(BOOL success, NSString * _Nullable savedIPAPath, NSString *message);

@interface MintBoxInstaller : NSObject
@property (nonatomic, assign, readonly) BOOL isBusy;

- (void)downloadAndInstallURL:(NSString *)urlString
                      entryId:(NSString *)entryId
                     bundleId:(nullable NSString *)bundleId
                     progress:(MintBoxProgressBlock)progressBlock
                   completion:(MintBoxCompleteBlock)completionBlock;
- (void)cancelCurrentTask;
+ (BOOL)launchBundleId:(NSString *)bundleId;
@end

NS_ASSUME_NONNULL_END
