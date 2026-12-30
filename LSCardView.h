#import <UIKit/UIKit.h>

// One app's picture: the screen without its status bar.
@interface LSCardView : UIControl
- (void)setThumbnail:(UIImage *)thumbnail;
// A full-size view of the running app, laid out for the portrait screen. `size` is the screen as the card faces it,
// and `angle` turns the view to face that way.
- (void)setLiveView:(UIView *)view screenSize:(CGSize)size portraitSize:(CGSize)portraitSize angle:(CGFloat)angle;
// The whole screen, shown upright without its status bar.
- (void)setHomePicture:(UIImage *)picture;
@end

// The app's icon and name, in the row under the cards.
@interface LSIconView : UIControl
- (id)initWithFrame:(CGRect)frame icon:(UIImage *)icon name:(NSString *)name;
@end

extern const CGFloat LSStatusBarHeight;
CGFloat LSIconRowHeight(void);
BOOL LSIsPad(void);
