#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MintBoxEntry : NSObject
@property (nonatomic, copy) NSString *entryId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSString *category;      // @"ports", @"games", @"tools"
@property (nonatomic, copy) NSString *categoryBadge; // @"ПОРТ", @"ИГРА", @"УТИЛИТА"
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSString *minIOS;
@property (nonatomic, copy) NSString *arch;
@property (nonatomic, copy) NSString *sizeText;
@property (nonatomic, copy) NSString *developer;
@property (nonatomic, copy) NSString *bundleId;
@property (nonatomic, copy) NSString *ipaURL;
@property (nonatomic, copy) NSString *iconName;
@property (nonatomic, copy) NSString *iconURL;
@property (nonatomic, copy) NSArray<NSString *> *screenshotURLs;
@property (nonatomic, copy) NSString *accentHex;
@property (nonatomic, assign) BOOL isModernPort;
@property (nonatomic, copy) NSString *portNote;
@property (nonatomic, copy) NSString *searchBlob;
@property (nonatomic, assign) double sizeMB;
@property (nonatomic, assign) BOOL compatibleCached;

+ (nullable instancetype)entryFromDictionary:(NSDictionary *)dict;
- (BOOL)isCompatibleWithCurrentIOS;
@end

@interface MintBoxCatalog : NSObject
+ (BOOL)isAppSyncUnifiedInstalled;
+ (BOOL)isAppInstalledWithBundleId:(NSString *)bundleId;
+ (NSDictionary<NSString *, NSString *> *)installedAppsVersionMap;
+ (BOOL)isVersion:(NSString *)catalogVer newerThan:(NSString *)installedVer;
+ (BOOL)isMinOSCompatibleWithDevice:(NSString *)minOS;
+ (uint64_t)deviceFreeDiskBytes;
+ (uint64_t)deviceTotalDiskBytes;
+ (uint64_t)mintBoxCacheBytes;
+ (void)clearMintBoxCache;
+ (NSString *)formatBytes:(uint64_t)bytes;
+ (double)estimatedInstallMBForEntry:(MintBoxEntry *)entry;
+ (NSString *)catalogURLString;
+ (NSArray<MintBoxEntry *> *)loadLocalCatalog;
+ (void)loadLocalCatalogAsync:(void (^)(NSArray<MintBoxEntry *> *entries))completion;
+ (void)fetchRemoteCatalogWithCompletion:(void (^)(NSArray<MintBoxEntry *> * _Nullable entries, NSString * _Nullable errorMsg))completion;
@end

NS_ASSUME_NONNULL_END
