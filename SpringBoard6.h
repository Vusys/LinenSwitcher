// The private SpringBoard API we use, checked against the 6.1.3 binary.
#import <UIKit/UIKit.h>

@interface SBApplication : NSObject
- (NSString *)displayIdentifier;
- (NSString *)bundleIdentifier; // differs from the display identifier for web clips, which share one process
- (NSString *)displayName;
- (NSString *)appSnapshotPath; // the folder of saved snapshots
- (NSString *)_defaultPNGPathForLaunchingOrientation:(UIInterfaceOrientation)orientation scale:(float)scale
                                    imageOrientation:(UIInterfaceOrientation *)imageOrientation
                                      resultingScale:(float *)resultingScale;
- (void)setActivationSetting:(unsigned)setting flag:(BOOL)flag;
- (void)setDeactivationSetting:(unsigned)setting flag:(BOOL)flag;
- (BOOL)isRunning;
- (BOOL)isWebApplication;
- (BOOL)hasBeenFrontmost;
- (void)setHasBeenFrontmost:(BOOL)frontmost;
@end

// Open the app with no transition. SBAppToAppWorkspaceTransaction's _setupAnimationFrom:to: looks for it.
enum { SBActivationSettingNoAnimate = 0x1b };

@interface SBApplicationController : NSObject
+ (instancetype)sharedInstance;
- (SBApplication *)applicationWithDisplayIdentifier:(NSString *)identifier;
- (NSArray *)webApplications;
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
- (int)currentIconListIndex; // the page of icons, from 0
// The first page of icons with everything but the wallpaper, drawn afresh. It takes about 80 ms on an iPod touch 4G.
- (UIImage *)homeScreenSnapshotInOrientation:(UIInterfaceOrientation)orientation;
@end

@interface SBWallpaperView : UIView
- (id)initWithOrientation:(UIInterfaceOrientation)orientation variant:(int)variant; // 1 = Home screen
@end

@interface SBAppSwitcherController : NSObject
+ (instancetype)sharedInstance;
- (void)_removeApplicationFromRecents:(SBApplication *)app;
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
// The part of a Home press that leaves the front app. Returns NO if there was nothing to leave.
- (BOOL)_handleButtonEventToSuspendDisplays:(BOOL)suspend displayWasSuspendedOut:(BOOL *)suspended;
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
