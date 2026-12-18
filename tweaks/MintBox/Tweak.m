// MintBox 95 — lightweight SpringBoard companion dylib (com.cocxace.mintbox)
// Logs launch & AppSync Unified presence cleanly; zero hooks, zero overhead.

#import <Foundation/Foundation.h>
#import "CocxaceLog.h"

static BOOL MintBoxHasAppSync(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *paths = @[
        @"/Library/MobileSubstrate/DynamicLibraries/AppSyncUnified-installd.dylib",
        @"/usr/lib/TweakInject/AppSyncUnified-installd.dylib",
        @"/var/lib/dpkg/info/ai.akemi.appsyncunified.list",
        @"/usr/bin/appinst"
    ];
    for (NSString *p in paths) {
        if ([fm fileExistsAtPath:p]) return YES;
    }
    return NO;
}

__attribute__((constructor)) static void initMintBox(void) {
    @autoreleasepool {
        CocxaceLog(@"MintBox", @"info", @"launch", @"MintBox 95 1.0.0 ready (AppSyncUnified=%d)", (int)MintBoxHasAppSync());
    }
}
