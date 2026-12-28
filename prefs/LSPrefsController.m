#import <Preferences/PSListController.h>

// Theos's PSSpecifier.h doesn't compile against the iOS 6 SDK.
@interface PSSpecifier : NSObject
- (id)propertyForKey:(NSString *)key;
@end

@interface LSPrefsController : PSListController
@end

@implementation LSPrefsController

- (id)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}

// Each row's key is the Info.plist entry it shows. stamp.sh fills those in.
- (id)infoValue:(PSSpecifier *)specifier {
    NSBundle *bundle = [NSBundle bundleForClass:[LSPrefsController class]];
    return [bundle objectForInfoDictionaryKey:[specifier propertyForKey:@"key"]];
}

@end
