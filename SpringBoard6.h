// The private SpringBoard API we use, checked against the 6.1.3 binary.
#import <UIKit/UIKit.h>

@interface SBApplication : NSObject
- (NSString *)displayIdentifier;
- (NSString *)displayName;
- (NSString *)appSnapshotPath; // the folder of saved snapshots
- (NSString *)_defaultPNGPathForLaunchingOrientation:(UIInterfaceOrientation)orientation scale:(float)scale
                                    imageOrientation:(UIInterfaceOrientation *)imageOrientation
                                      resultingScale:(float *)resultingScale;
- (void)setActivationSetting:(unsigned)setting flag:(BOOL)flag;
@end

// Open the app with no transition. SBAppToAppWorkspaceTransaction's _setupAnimationFrom:to: looks for it.
enum { SBActivationSettingNoAnimate = 0x1b };

@interface SBApplicationController : NSObject
+ (instancetype)sharedInstance;
- (SBApplication *)applicationWithDisplayIdentifier:(NSString *)identifier;
@end

@interface SBIcon : NSObject
- (UIImage *)getIconImage:(int)format; // 2 = Home screen size
- (void)launchFromViewSwitcher; // what the stock switcher calls; unlike -launch, works with an app in front
@end

@interface SBIconModel : NSObject
- (SBIcon *)applicationIconForDisplayIdentifier:(NSString *)identifier;
- (BOOL)isIconVisible:(SBIcon *)icon;
@end

@interface SBIconController : NSObject
+ (instancetype)sharedInstance;
- (SBIconModel *)model;
@end

@interface SBAppSwitcherModel : NSObject
+ (instancetype)sharedInstance;
- (NSArray *)snapshot; // display identifiers, most recent first
@end

@interface SBUIController : NSObject
+ (instancetype)sharedInstance;
- (BOOL)_canActivateShowcaseIgnoringTouches:(BOOL)ignoringTouches;
- (void)_toggleSwitcher;
- (BOOL)clickedMenuButton;
// A picture of the app as it is now, or nil. Its frame is where the app is on the portrait screen.
+ (UIView *)_zoomViewWithIOSurfaceSnapshotOfApp:(SBApplication *)app includeStatusBar:(BOOL)statusBar includeBanner:(BOOL)banner;
@end

@interface UIStatusBar : UIView
- (void)setOrientation:(UIInterfaceOrientation)orientation;
- (void)requestStyle:(UIStatusBarStyle)style;
@end

@interface SpringBoard : UIApplication
- (SBApplication *)_accessibilityFrontMostApplication; // nil on the Home screen
- (UIInterfaceOrientation)activeInterfaceOrientation;
@end
