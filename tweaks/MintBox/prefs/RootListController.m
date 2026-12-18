#import <Preferences/PSListController.h>

@interface MintBoxRootListController : PSListController
@end

@implementation MintBoxRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

@end
