#import <UIKit/UIKit.h>

// The page of icons to draw while SpringBoard makes a picture of the Home screen, and 0 the rest of the time.
extern NSInteger LSHomePageToDraw;

// The switch in Settings. Read afresh each time, so that it works without a respring.
BOOL LSEnabled(void);

@interface LSSwitcher : NSObject
+ (LSSwitcher *)sharedSwitcher;
// On screen, including while it zooms away.
@property (nonatomic, readonly, getter=isShowing) BOOL showing;
@property (nonatomic, readonly, getter=isClosing) BOOL closing;
- (void)show;
// Back to where the user was.
- (void)close;
// Out of the way of something else. Does nothing if the switcher is already closing.
- (void)fadeOut;
- (void)removeNow;
// What was being opened is on screen, whether or not the switcher opened it.
- (void)appIsReady;
- (void)orientationChanged;
- (void)openPage:(NSInteger)page;
- (void)scrollToPage:(NSInteger)page;
- (void)quitPage:(NSInteger)page;
// Asks first.
- (void)askToQuitAll;
- (void)quitAll;
@end
