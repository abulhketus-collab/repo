#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MintBoxEntry : NSObject
@property (nonatomic, copy) NSString *entryId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSString *category;      // @"ports", @"games", @"tools"
@property (nonatomic, copy) NSString *categoryBadge; // @"ПОРТ", @"ИГРА", @"УТИЛИТА", @"ЭМУЛЯТОР"
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSString *minIOS;
@property (nonatomic, copy) NSString *arch;
@property (nonatomic, copy) NSString *sizeText;
@property (nonatomic, copy) NSString *developer;
@property (nonatomic, copy) NSString *bundleId;
@property (nonatomic, copy) NSString *ipaURL;
@property (nonatomic, copy) NSString *iconName;      // bundled PNG base name (e.g. @"art_discord")
@property (nonatomic, copy) NSString *iconURL;       // optional remote PNG URL
@property (nonatomic, copy) NSString *accentHex;     // retro accent hex
@property (nonatomic, assign) BOOL isModernPort;
@property (nonatomic, copy) NSString *portNote;

+ (nullable instancetype)entryFromDictionary:(NSDictionary *)dict;
@end

@interface MintBoxCatalog : NSObject
+ (BOOL)isAppSyncUnifiedInstalled;
+ (BOOL)isAppInstalledWithBundleId:(NSString *)bundleId;
+ (NSString *)catalogURLString;
+ (NSArray<MintBoxEntry *> *)loadLocalCatalog;
+ (void)fetchRemoteCatalogWithCompletion:(void (^)(NSArray<MintBoxEntry *> * _Nullable entries, NSString * _Nullable errorMsg))completion;
@end

NS_ASSUME_NONNULL_END
