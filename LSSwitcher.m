#import "LSSwitcher.h"
#import "LSCardView.h"
#import "LSThumbnail.h"
#import "SpringBoard6.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static const CGFloat kCardScale = 0.56; // card width as a fraction of the screen's
static const CGFloat kCardGap = 16;
static const CGFloat kIconPitch = 110;  // icons are closer together than cards, so the row moves more slowly
static const CGFloat kRowGap = 22;
static const NSInteger kCardsEachSide = 2; // loaded either side of the current one
static const NSInteger kIconsEachSide = 4;
static const NSTimeInterval kZoomDuration = 0.35;
static const NSTimeInterval kFadeDuration = 0.15;
static const NSTimeInterval kLaunchTimeout = 3;

// The scroll view is one card wide, so that its offset counts cards. This finds the cards on either side of it.
@interface LSContentView : UIView
@property (nonatomic, weak) UIScrollView *scrollView;
@end

@implementation LSContentView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit != self) return hit;
    for (UIView *card in self.scrollView.subviews) {
        if (![card isKindOfClass:[LSCardView class]]) continue;
        UIView *cardHit = [card hitTest:[self convertPoint:point toView:card] withEvent:event];
        if (cardHit) return cardHit;
    }
    return self;
}
@end

@interface LSSwitcher () <UIScrollViewDelegate, UIGestureRecognizerDelegate>
@end

@implementation LSSwitcher {
    UIWindow *_window;
    LSContentView *_content;
    UIScrollView *_scroller;
    UIView *_iconRow;
    NSArray *_apps;
    SBApplication *_frontApp;
    UIView *_liveView; // the front app as it was when the switcher opened
    CGSize _size;      // the screen, the way the front app faces
    CGFloat _angle;
    NSInteger _page;
    NSMutableDictionary *_cards; // page number -> LSCardView
    NSMutableDictionary *_icons; // page number -> LSIconView
    NSMutableDictionary *_pictures; // page number -> UIImage, held until scrolling stops
    BOOL _moving;
    BOOL _waitingForZoom;
    BOOL _waitingForApp;
}

+ (LSSwitcher *)sharedSwitcher {
    static LSSwitcher *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [LSSwitcher new]; });
    return shared;
}

- (BOOL)isShowing {
    return _window != nil;
}

#pragma mark - Apps

- (SBIcon *)iconForApp:(SBApplication *)app {
    SBIconModel *model = [(SBIconController *)[objc_getClass("SBIconController") sharedInstance] model];
    SBIcon *icon = [model applicationIconForDisplayIdentifier:[app displayIdentifier]];
    return icon && [model isIconVisible:icon] ? icon : nil;
}

// The front app first, then SpringBoard's own recents.
- (NSArray *)recentApps {
    NSMutableArray *apps = [NSMutableArray array];
    if (_frontApp && [self iconForApp:_frontApp]) [apps addObject:_frontApp];

    SBApplicationController *controller = [objc_getClass("SBApplicationController") sharedInstance];
    for (NSString *identifier in [[objc_getClass("SBAppSwitcherModel") sharedInstance] snapshot]) {
        SBApplication *app = [controller applicationWithDisplayIdentifier:identifier];
        if (app && ![apps containsObject:app] && [self iconForApp:app]) [apps addObject:app];
    }
    return apps;
}

#pragma mark - Showing and closing

- (void)show {
    if (_window) return;
    _frontApp = [(SpringBoard *)[UIApplication sharedApplication] _accessibilityFrontMostApplication];
    _apps = [self recentApps];
    if (![_apps containsObject:_frontApp]) _frontApp = nil;
    if (_frontApp) {
        _liveView = [objc_getClass("SBUIController") _zoomViewWithIOSurfaceSnapshotOfApp:_frontApp includeStatusBar:NO
                                                                           includeBanner:NO];
    }

    // Above the status bar, whose colour is the front app's. The switcher has its own.
    _window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    _window.windowLevel = UIWindowLevelStatusBar + 1;
    [self buildContentAtPage:0];
    _window.hidden = NO;

    // Over an app, the first frame already matches what was on screen. Fading as well would show the app twice.
    if (!_frontApp) {
        _window.alpha = 0;
        [UIView animateWithDuration:kFadeDuration animations:^{ _window.alpha = 1; }];
    }

    _scroller.transform = _frontApp ? [self zoomForPage:0] : CGAffineTransformMakeTranslation(_size.width * 0.7, 0);
    [self setIconRowHidden:YES];
    _moving = YES;
    UIWindow *window = _window;
    [UIView animateWithDuration:kZoomDuration delay:0
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        _scroller.transform = CGAffineTransformIdentity;
        [self setIconRowHidden:NO];
    } completion:^(BOOL finished) {
        if (window == _window && !_scroller.dragging && !_scroller.decelerating) [self stoppedMoving];
    }];
}

// Scales the whole deck so that one card covers the screen below the status bar.
- (CGAffineTransform)zoomForPage:(NSInteger)page {
    CGFloat pageWidth = _scroller.bounds.size.width;
    CGFloat scale = _size.width / (pageWidth - kCardGap);
    CGFloat cardX = page * pageWidth - _scroller.contentOffset.x; // from the middle of the scroll view
    CGFloat moveY = (_size.height + LSStatusBarHeight) / 2 - _scroller.center.y;
    return CGAffineTransformScale(CGAffineTransformMakeTranslation(-cardX * scale, moveY), scale, scale);
}

- (void)setIconRowHidden:(BOOL)hidden {
    _iconRow.alpha = hidden ? 0 : 1;
}

- (void)close {
    if (!_window || _closing) return;
    if (_frontApp) [self openPage:[_apps indexOfObject:_frontApp]];
    else [self fadeOut];
}

- (void)openPage:(NSInteger)page {
    if (!_window || _closing || page < 0 || page >= (NSInteger)_apps.count) return;
    SBApplication *app = _apps[page];
    SBIcon *icon = [self iconForApp:app];

    _closing = YES;
    _window.userInteractionEnabled = NO;
    [_scroller setContentOffset:_scroller.contentOffset animated:NO];
    // Coming back from far along the row, start from close by so that the card is loaded and not off in the distance.
    if (labs(page - _page) > 1) _scroller.contentOffset = CGPointMake(page * _scroller.bounds.size.width, 0);
    [_scroller bringSubviewToFront:_cards[@(page)]];

    _waitingForZoom = YES;
    _waitingForApp = app != _frontApp;
    UIWindow *window = _window;
    [UIView animateWithDuration:kZoomDuration delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        _scroller.transform = [self zoomForPage:page];
        [self setIconRowHidden:YES];
    } completion:^(BOOL finished) {
        if (window != _window) return;
        _waitingForZoom = NO;
        [self finishIfReady];
    }];
    if (!_waitingForApp) return;

    // The app opens underneath, with no animation of its own. Doing it on the next turn lets the zoom start first.
    dispatch_async(dispatch_get_main_queue(), ^{
        [app setActivationSetting:SBActivationSettingNoAnimate flag:YES];
        [icon launchFromViewSwitcher];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kLaunchTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (window == _window) [self appIsReady];
    });
}

- (void)appIsReady {
    if (!_waitingForApp) return;
    _waitingForApp = NO;
    [self finishIfReady];
}

- (void)finishIfReady {
    if (!_waitingForZoom && !_waitingForApp) [self fadeAndRemove];
}

- (void)fadeOut {
    if (!_window || _closing) return;
    _closing = YES;
    _window.userInteractionEnabled = NO;
    [self fadeAndRemove];
}

- (void)fadeAndRemove {
    UIWindow *window = _window;
    // iOS 6 fades each layer by itself, so whatever is behind a card would show through it. Flatten them first.
    window.layer.rasterizationScale = [UIScreen mainScreen].scale;
    window.layer.shouldRasterize = YES;
    [UIView animateWithDuration:kFadeDuration animations:^{
        window.alpha = 0;
    } completion:^(BOOL finished) {
        if (window == _window) [self removeNow];
    }];
}

- (void)removeNow {
    _window.hidden = YES;
    _scroller.delegate = nil;
    _window = nil;
    _content = nil;
    _scroller = nil;
    _iconRow = nil;
    _cards = nil;
    _icons = nil;
    _pictures = nil;
    _moving = NO;
    _apps = nil;
    _frontApp = nil;
    _liveView = nil;
    _closing = NO;
    _waitingForZoom = NO;
    _waitingForApp = NO;
}

- (void)orientationChanged {
    if (_window && !_closing) [self buildContentAtPage:_page];
}

#pragma mark - Layout

// Notification Center's linen, darker at the top and bottom. One opaque picture is cheaper to animate over than
// a pattern with a gradient on top.
- (UIImage *)backgroundOfSize:(CGSize)size {
    static UIImage *background;
    if (background && CGSizeEqualToSize(background.size, size)) return background;

    CGRect bounds = CGRectMake(0, 0, size.width, size.height);
    UIGraphicsBeginImageContextWithOptions(size, YES, 0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    UIImage *linen = [UIImage imageNamed:@"BulletinListLinen"];
    [(linen ? [UIColor colorWithPatternImage:linen] : [UIColor underPageBackgroundColor]) setFill];
    CGContextFillRect(context, bounds);

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat colors[] = {0, 0, 0, 0.6,  0, 0, 0, 0.1,  0, 0, 0, 0.1,  0, 0, 0, 0.6};
    CGFloat locations[] = {0, 0.2, 0.8, 1};
    CGGradientRef shade = CGGradientCreateWithColorComponents(space, colors, locations, 4);
    CGContextDrawLinearGradient(context, shade, CGPointZero, CGPointMake(0, size.height), 0);
    CGGradientRelease(shade);
    CGColorSpaceRelease(space);

    background = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return background;
}

- (void)buildContentAtPage:(NSInteger)page {
    _scroller.delegate = nil;
    [_content removeFromSuperview];

    // The window stays portrait, as SpringBoard's are. The content turns to match the front app.
    CGRect screen = _window.bounds;
    _size = screen.size;
    _angle = 0;
    UIInterfaceOrientation orientation = [(SpringBoard *)[UIApplication sharedApplication] activeInterfaceOrientation];
    switch (orientation) {
        case UIInterfaceOrientationLandscapeLeft:      _angle = -M_PI_2; break;
        case UIInterfaceOrientationLandscapeRight:     _angle = M_PI_2; break;
        case UIInterfaceOrientationPortraitUpsideDown: _angle = M_PI; break;
        default: break;
    }
    if (UIInterfaceOrientationIsLandscape(orientation)) _size = CGSizeMake(_size.height, _size.width);
    CGRect bounds = CGRectMake(0, 0, _size.width, _size.height);

    _content = [[LSContentView alloc] initWithFrame:bounds];
    _content.center = CGPointMake(CGRectGetMidX(screen), CGRectGetMidY(screen));
    _content.transform = CGAffineTransformMakeRotation(_angle);
    [_window addSubview:_content];

    UIImageView *background = [[UIImageView alloc] initWithFrame:bounds];
    background.image = [self backgroundOfSize:_size];
    [_content addSubview:background];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(backgroundTapped)];
    tap.delegate = self;
    [_content addGestureRecognizer:tap];

    CGFloat areaHeight = _size.height - LSStatusBarHeight;
    CGFloat cardWidth = roundf(_size.width * kCardScale);
    CGFloat cardHeight = cardWidth * areaHeight / _size.width;
    CGFloat pageWidth = cardWidth + kCardGap;
    CGFloat top = LSStatusBarHeight + roundf((areaHeight - cardHeight - kRowGap - LSIconRowHeight) / 2);
    CGFloat iconTop = roundf(top + cardHeight + kRowGap);

    _iconRow = [[UIView alloc] initWithFrame:CGRectMake(roundf((_size.width - kIconPitch) / 2), iconTop,
                                                        kIconPitch * MAX(_apps.count, 1), LSIconRowHeight)];
    [_content addSubview:_iconRow];

    _scroller = [[UIScrollView alloc] initWithFrame:CGRectMake((_size.width - pageWidth) / 2, top, pageWidth, cardHeight)];
    _scroller.contentSize = CGSizeMake(pageWidth * _apps.count, cardHeight);
    _scroller.decelerationRate = UIScrollViewDecelerationRateFast;
    _scroller.clipsToBounds = NO;
    _scroller.alwaysBounceHorizontal = YES;
    _scroller.showsHorizontalScrollIndicator = NO;
    _scroller.scrollsToTop = NO;
    [_content addSubview:_scroller];
    _content.scrollView = _scroller;
    [_content addGestureRecognizer:_scroller.panGestureRecognizer]; // swipe anywhere

    // Last, so that a card zooming up goes behind it.
    UIStatusBar *statusBar = [[objc_getClass("UIStatusBar") alloc]
        initWithFrame:CGRectMake(0, 0, _size.width, LSStatusBarHeight)];
    [statusBar setOrientation:orientation];
    [statusBar requestStyle:UIStatusBarStyleBlackOpaque];
    statusBar.userInteractionEnabled = NO;
    [_content addSubview:statusBar];

    if (!_apps.count) {
        UILabel *label = [[UILabel alloc] initWithFrame:bounds];
        label.text = @"No Recent Apps";
        label.textAlignment = NSTextAlignmentCenter;
        label.font = [UIFont boldSystemFontOfSize:20];
        label.textColor = [UIColor lightGrayColor];
        label.backgroundColor = [UIColor clearColor];
        [_content addSubview:label];
    }

    _cards = [NSMutableDictionary dictionary];
    _icons = [NSMutableDictionary dictionary];
    _pictures = [NSMutableDictionary dictionary];
    _moving = NO;
    _page = page;
    _scroller.contentOffset = CGPointMake(pageWidth * page, 0);
    _scroller.delegate = self;
    [self moveIconRow];
    [self loadPages];
}

static void removeFarViews(NSMutableDictionary *views, NSInteger page, NSInteger distance) {
    for (NSNumber *key in [views allKeys]) {
        if (labs([key integerValue] - page) <= distance) continue;
        [views[key] removeFromSuperview];
        [views removeObjectForKey:key];
    }
}

- (void)loadPages {
    // Changes to off-screen cards wait until scrolling stops, but a long flick drops some as it goes to save memory.
    removeFarViews(_cards, _page, _moving ? kCardsEachSide * 2 : kCardsEachSide);
    removeFarViews(_icons, _page, _moving ? kIconsEachSide * 2 : kIconsEachSide);
    [self showPictures];

    // The current card first, then outwards, so that pictures load in the order they matter.
    for (NSInteger distance = 0; distance <= kIconsEachSide; distance++) {
        [self loadPage:_page + distance card:distance <= kCardsEachSide];
        if (distance) [self loadPage:_page - distance card:distance <= kCardsEachSide];
    }
}

- (void)showPictures {
    for (NSNumber *key in [_pictures allKeys]) {
        if (_moving && labs([key integerValue] - _page) > 1) continue;
        [_cards[key] setThumbnail:_pictures[key]];
        if (!_moving) [self drawEarly:_pictures[key]];
        [_pictures removeObjectForKey:key];
    }
}

// The first time a picture is drawn costs about three frames, which shows if it is when its card scrolls into view.
// Drawing it now, as a speck too faint to see, gets that over with while nothing is moving.
- (void)drawEarly:(UIImage *)picture {
    UIImageView *speck = [[UIImageView alloc] initWithFrame:CGRectMake(0, _size.height / 2, 1, 1)];
    speck.image = picture;
    speck.alpha = 0.02;
    [_content addSubview:speck];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{
        [speck removeFromSuperview];
    });
}

- (void)stoppedMoving {
    _moving = NO;
    if (!_closing) [self loadPages];
}

- (void)loadPage:(NSInteger)page card:(BOOL)wantsCard {
    if (page < 0 || page >= (NSInteger)_apps.count) return;
    SBApplication *app = _apps[page];

    if (!_icons[@(page)]) {
        LSIconView *icon = [[LSIconView alloc] initWithFrame:CGRectMake(page * kIconPitch, 0, kIconPitch, LSIconRowHeight)
                                                        icon:[[self iconForApp:app] getIconImage:2] name:[app displayName]];
        icon.tag = page;
        [icon addTarget:self action:@selector(pageTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_iconRow addSubview:icon];
        _icons[@(page)] = icon;
    }

    if (!wantsCard || _cards[@(page)]) return;
    CGSize pageSize = _scroller.bounds.size;
    LSCardView *card = [[LSCardView alloc] initWithFrame:CGRectMake(page * pageSize.width + kCardGap / 2, 0,
                                                                    pageSize.width - kCardGap, pageSize.height)];
    card.tag = page;
    [card addTarget:self action:@selector(pageTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_scroller addSubview:card];
    _cards[@(page)] = card;

    if (app == _frontApp && _liveView) {
        [card setLiveView:_liveView screenSize:_size portraitSize:_window.bounds.size angle:-_angle];
        return;
    }
    __weak LSCardView *weakCard = card;
    LSLoadThumbnail(app, CGSizeMake(_size.width, _size.height - LSStatusBarHeight),
                    ^BOOL { return weakCard.superview != nil; },
                    ^(UIImage *image) {
        if (!image || !weakCard || _cards[@(page)] != weakCard) return;
        _pictures[@(page)] = image;
        [self showPictures];
    });
}

#pragma mark - Scrolling

- (void)moveIconRow {
    CGFloat progress = _scroller.contentOffset.x / _scroller.bounds.size.width;
    _iconRow.transform = CGAffineTransformMakeTranslation(-progress * kIconPitch, 0);
}

- (NSInteger)pageAtOffset:(CGFloat)x {
    NSInteger page = lroundf(x / _scroller.bounds.size.width);
    return MAX(0, MIN(page, (NSInteger)_apps.count - 1));
}

- (void)scrollViewDidScroll:(UIScrollView *)scroller {
    [self moveIconRow];
    NSInteger page = [self pageAtOffset:scroller.contentOffset.x];
    if (page == _page) return;
    _page = page;
    [self loadPages];
}

// A flick can pass several cards, but always stops on one.
- (void)scrollViewWillEndDragging:(UIScrollView *)scroller withVelocity:(CGPoint)velocity
              targetContentOffset:(inout CGPoint *)target {
    NSInteger page = [self pageAtOffset:target->x];
    if (page == _page && fabsf(velocity.x) > 0.2) page += velocity.x > 0 ? 1 : -1;
    page = MAX(0, MIN(page, (NSInteger)_apps.count - 1));
    target->x = page * scroller.bounds.size.width;
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scroller {
    _moving = YES;
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scroller willDecelerate:(BOOL)decelerate {
    if (!decelerate) [self stoppedMoving];
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scroller {
    [self stoppedMoving];
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scroller {
    [self stoppedMoving];
}

- (void)scrollToPage:(NSInteger)page {
    _moving = YES;
    [_scroller setContentOffset:CGPointMake(page * _scroller.bounds.size.width, 0) animated:YES];
}

#pragma mark - Taps

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    return ![touch.view isKindOfClass:[UIControl class]];
}

- (void)backgroundTapped {
    [self close];
}

- (void)pageTapped:(UIControl *)control {
    if (!_scroller.decelerating) [self openPage:control.tag];
}

@end
