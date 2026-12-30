#import "LSCardView.h"
#import <QuartzCore/QuartzCore.h>

const CGFloat LSStatusBarHeight = 20;
static const CGFloat kShadowSize = 14;

BOOL LSIsPad(void) {
    return [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad;
}

// iPad icons are 72 points and iPhone ones 57, with the name underneath.
CGFloat LSIconRowHeight(void) {
    return LSIsPad() ? 98 : 84;
}

// Drawn once and stretched. A live layer shadow is blurred again on every frame of an animation.
static UIImage *shadowImage(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGFloat side = kShadowSize * 4;
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
        CGContextRef context = UIGraphicsGetCurrentContext();
        CGContextSetShadowWithColor(context, CGSizeMake(0, 3), kShadowSize - 4, [UIColor colorWithWhite:0 alpha:0.9].CGColor);
        [[UIColor blackColor] setFill];
        CGContextFillRect(context, CGRectMake(kShadowSize, kShadowSize, side - 2 * kShadowSize, side - 2 * kShadowSize));
        CGFloat cap = kShadowSize * 2 - 1;
        image = [UIGraphicsGetImageFromCurrentImageContext() resizableImageWithCapInsets:UIEdgeInsetsMake(cap, cap, cap, cap)];
        UIGraphicsEndImageContext();
    });
    return image;
}

@implementation LSCardView {
    UIImageView *_picture;
}

- (id)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    UIImageView *shadow = [[UIImageView alloc] initWithFrame:CGRectInset(self.bounds, -kShadowSize, -kShadowSize)];
    shadow.image = shadowImage();
    [self addSubview:shadow];

    _picture = [[UIImageView alloc] initWithFrame:self.bounds];
    _picture.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1];
    _picture.opaque = YES;
    _picture.clipsToBounds = YES;
    [self addSubview:_picture];
    return self;
}

- (void)setThumbnail:(UIImage *)thumbnail {
    _picture.image = thumbnail;
}

- (void)setLiveView:(UIView *)view screenSize:(CGSize)size portraitSize:(CGSize)portraitSize angle:(CGFloat)angle {
    CGFloat scale = self.bounds.size.width / size.width;
    UIView *screen = [[UIView alloc] initWithFrame:CGRectMake(0, 0, portraitSize.width, portraitSize.height)];
    [screen addSubview:view];
    screen.center = CGPointMake(size.width / 2 * scale, (size.height / 2 - LSStatusBarHeight) * scale);
    screen.transform = CGAffineTransformScale(CGAffineTransformMakeRotation(angle), scale, scale);
    [_picture addSubview:screen];
}

- (void)setHomePicture:(UIImage *)picture {
    CGSize size = picture.size, card = self.bounds.size;
    CGFloat scale = MIN(card.width / size.width, card.height / (size.height - LSStatusBarHeight));
    UIImageView *view = [[UIImageView alloc] initWithImage:picture];
    view.frame = CGRectMake((card.width - size.width * scale) / 2, -LSStatusBarHeight * scale,
                            size.width * scale, size.height * scale);
    [_picture addSubview:view];
}

@end

@implementation LSIconView

- (id)initWithFrame:(CGRect)frame icon:(UIImage *)icon name:(NSString *)name {
    if (!(self = [super initWithFrame:frame])) return nil;

    UIImageView *iconView = [[UIImageView alloc] initWithImage:icon];
    CGRect iconFrame = iconView.frame;
    iconFrame.origin.x = roundf((frame.size.width - iconFrame.size.width) / 2);
    iconView.frame = iconFrame;
    [self addSubview:iconView];

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(2, LSIconRowHeight() - 18, frame.size.width - 4, 18)];
    label.text = name;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont boldSystemFontOfSize:12];
    label.textColor = [UIColor whiteColor];
    label.shadowColor = [UIColor colorWithWhite:0 alpha:0.8];
    label.shadowOffset = CGSizeMake(0, 1);
    label.backgroundColor = [UIColor clearColor];
    [self addSubview:label];

    self.isAccessibilityElement = YES;
    self.accessibilityLabel = name;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    return self;
}

@end
