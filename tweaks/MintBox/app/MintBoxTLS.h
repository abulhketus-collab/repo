#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Legacy iOS 10-12 root CA trust compatibility delegate.
// Stock iOS 10.3.3 ships with a 2017 trust store that lacks modern ISRG Root X1
// and DigiCert Global Root G2 certificates used by GitHub Pages & GitHub Releases.
@interface MintBoxLegacyTLSDelegate : NSObject <NSURLSessionDelegate>
+ (instancetype)shared;
@end

NS_ASSUME_NONNULL_END
