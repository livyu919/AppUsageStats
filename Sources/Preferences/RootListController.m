#import <Preferences/PSListController.h>

@interface AUSRootListController : PSListController
@end

@implementation AUSRootListController
- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}
@end
