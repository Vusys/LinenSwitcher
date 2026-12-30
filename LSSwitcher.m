#import "LSSwitcher.h"
#import "LSCardView.h"
#import "LSThumbnail.h"
#import "SpringBoard6.h"
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <objc/runtime.h>

static const CGFloat kCardGap = 16;
static const CGFloat kRowGap = 22;
static const NSInteger kCardsEachSide = 2; // loaded either side of the current one
static const NSInteger kIconsEachSide = 4;
static const NSTimeInterval kZoomDuration = 0.35;
static const NSTimeInterval kFadeDuration = 0.15;
static const NSTimeInterval kLaunchTimeout = 3;
static const CGFloat kQuitDistance = 0.4; // how much of its height a card must be dragged up to quit the app
static const CGFloat kQuitVelocity = 500; // or how fast it must be flicked

// Card width as a fraction of the screen's. An iPad has more room above and below.
static CGFloat cardScale(void) {
    return LSIsPad() ? 0.64 : 0.56;
}

// Icons are closer together than cards, so the row moves more slowly.
static CGFloat iconPitch(void) {
    return LSIsPad() ? 136 : 110;
}

NSInteger LSHomePageToDraw;

BOOL LSEnabled(void) {
    CFStringRef domain = CFSTR("com.vusys.linenswitcher");
    CFPreferencesAppSynchronize(domain);
    Boolean exists = false;
    Boolean enabled = CFPreferencesGetAppBooleanValue(CFSTR("Enabled"), domain, &exists);
    return !exists || enabled;
}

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

// A scroll view doesn't take a touch back from a control by default. The icons get theirs at once, as they are outside
// it, so dragging one would never scroll.
@interface LSScrollView : UIScrollView
@end

@implementation LSScrollView
- (BOOL)touchesShouldCancelInContentView:(UIView *)view {
    return YES;
}
@end

@interface LSSwitcher () <UIScrollViewDelegate, UIGestureRecognizerDelegate, UIActionSheetDelegate>
@end

@implementation LSSwitcher {
    UIWindow *_window;
    LSContentView *_content;
    UIScrollView *_scroller;
    UIView *_iconRow;
    NSMutableArray *_apps; // a page each. The first is the Home screen, as NSNull.
    SBApplication *_frontApp;
    UIView *_liveView; // the front app as it was when the switcher opened
    UIImage *_homePicture; // kept between uses, as it is slow to make
    NSInteger _homePicturePage;
    UIInterfaceOrientation _homePictureOrientation;
    UIPanGestureRecognizer *_swipe;
    LSCardView *_swipedCard;
    SBApplication *_appToQuit; // the app in front, which has to leave the screen first
    UIActionSheet *_quitAllSheet;
    NSArray *_appsToQuit; // all of them, once the switcher has gone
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

// The Home screen, the front app, then SpringBoard's own recents.
- (NSMutableArray *)pages {
    NSMutableArray *apps = [NSMutableArray arrayWithObject:[NSNull null]];
    if (_frontApp && [self iconForApp:_frontApp]) [apps addObject:_frontApp];

    SBApplicationController *controller = [objc_getClass("SBApplicationController") sharedInstance];
    for (NSString *identifier in [[objc_getClass("SBAppSwitcherModel") sharedInstance] snapshot]) {
        SBApplication *app = [controller applicationWithDisplayIdentifier:identifier];
        if (app && ![apps containsObject:app] && [self iconForApp:app]) [apps addObject:app];
    }
    return apps;
}

// Nil for the Home screen.
- (SBApplication *)appAtPage:(NSInteger)page {
    id app = _apps[page];
    return app == [NSNull null] ? nil : app;
}

// Where the user came from, unless that is about to quit.
- (NSInteger)frontPage {
    return _frontApp && !_appsToQuit ? [_apps indexOfObject:_frontApp] : 0;
}

#pragma mark - Showing and closing

- (void)show {
    if (_window) return;
    _frontApp = [(SpringBoard *)[UIApplication sharedApplication] _accessibilityFrontMostApplication];
    _apps = [self pages];
    if (![_apps containsObject:_frontApp]) _frontApp = nil;
    if (_frontApp) {
        _liveView = [objc_getClass("SBUIController") _zoomViewWithIOSurfaceSnapshotOfApp:_frontApp includeStatusBar:NO
                                                                           includeBanner:NO];
    }
    if (!_frontApp || !_homePicture || _homePicturePage != [self homePage]
        || _homePictureOrientation != [self homeOrientation])
        [self updateHomePicture];

    // Above the status bar, whose colour is the front app's. The switcher has its own.
    _window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    _window.windowLevel = UIWindowLevelStatusBar + 1;
    [self buildContentAtPage:[self frontPage]];
    _window.hidden = NO;

    // The first frame matches what was already on screen.
    _scroller.transform = [self zoomForPage:_page];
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
    [self openPage:[self frontPage]];
}

- (void)openPage:(NSInteger)page {
    if (!_window || _closing || page < 0 || page >= (NSInteger)_apps.count) return;
    SBApplication *app = [self appAtPage:page];
    SBIcon *icon = [self iconForApp:app];

    [self dismissQuitAllSheet];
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

    // It opens underneath, where any animation of its own can't be seen. Doing it on the next turn lets the zoom
    // start first.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!app) {
            SBUIController *controller = [objc_getClass("SBUIController") sharedInstance];
            if (![controller _handleButtonEventToSuspendDisplays:YES displayWasSuspendedOut:NULL]) [self appIsReady];
            return;
        }
        [app setActivationSetting:SBActivationSettingNoAnimate flag:YES];
        [icon launchFromViewSwitcher];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kLaunchTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (window == _window) [self appIsReady];
    });
}

- (NSInteger)homePage {
    return MAX(0, [(SBIconController *)[objc_getClass("SBIconController") sharedInstance] currentIconListIndex]);
}

// Only an iPad's Home screen turns.
- (UIInterfaceOrientation)homeOrientation {
    return LSIsPad() ? [(SpringBoard *)[UIApplication sharedApplication] activeInterfaceOrientation]
                     : UIInterfaceOrientationPortrait;
}

- (void)updateHomePicture {
    CGRect bounds = [UIScreen mainScreen].bounds;
    _homePictureOrientation = [self homeOrientation];
    if (UIInterfaceOrientationIsLandscape(_homePictureOrientation))
        bounds = CGRectMake(0, 0, bounds.size.height, bounds.size.width);
    _homePicturePage = [self homePage];
    LSHomePageToDraw = _homePicturePage;
    UIImage *icons = [[objc_getClass("SBIconController") sharedInstance]
        homeScreenSnapshotInOrientation:_homePictureOrientation];
    LSHomePageToDraw = 0;
    UIView *wallpaper = [[objc_getClass("SBWallpaperView") alloc] initWithOrientation:_homePictureOrientation variant:1];
    wallpaper.frame = bounds;

    UIGraphicsBeginImageContextWithOptions(bounds.size, YES, 0);
    [wallpaper.layer renderInContext:UIGraphicsGetCurrentContext()];
    [icons drawInRect:bounds];
    _homePicture = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
}

// With an app in front, nobody can see SpringBoard pause to draw this.
- (void)updateHomePictureIfHidden {
    if (!LSEnabled()) {
        _homePicture = nil;
        return;
    }
    if (!_window && [(SpringBoard *)[UIApplication sharedApplication] _accessibilityFrontMostApplication])
        [self updateHomePicture];
}

- (void)appIsReady {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(updateHomePictureIfHidden) object:nil];
    [self performSelector:@selector(updateHomePictureIfHidden) withObject:nil afterDelay:1];
    if (_appToQuit) {
        SBApplication *app = _appToQuit;
        _appToQuit = nil;
        if (app != [(SpringBoard *)[UIApplication sharedApplication] _accessibilityFrontMostApplication]) [self quitApp:app];
        return;
    }
    if (!_waitingForApp) return;
    _waitingForApp = NO;
    [self finishIfReady];
}

- (void)finishIfReady {
    if (!_waitingForZoom && !_waitingForApp) [self fadeAndRemove];
}

- (void)fadeOut {
    if (!_window || _closing) return;
    [self dismissQuitAllSheet];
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
    [self dismissQuitAllSheet];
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
    _swipe = nil;
    _swipedCard = nil;
    _closing = NO;
    _waitingForZoom = NO;
    _waitingForApp = NO;

    NSArray *apps = _appsToQuit;
    _appsToQuit = nil;
    for (SBApplication *app in apps) [self quitApp:app];
}

- (void)orientationChanged {
    if (!_window || _closing) return;
    if (_homePictureOrientation != [self homeOrientation]) [self updateHomePicture];
    [self buildContentAtPage:_page];
}

#pragma mark - Layout

// As long as the screen, so that it covers either orientation. It fades from top to bottom, so it can't be
// tiled. SpringBoard has a separate one for 4-inch screens.
static UIImage *linenForLength(CGFloat length) {
    UIImage *tall = length > 480 ? [UIImage imageNamed:@"BulletinListLinen-568h"] : nil;
    return tall ?: [UIImage imageNamed:@"BulletinListLinen"];
}

// Notification Center's linen, darker at the top and bottom. One opaque picture is cheaper to animate over than
// linen with a gradient on top.
- (UIImage *)backgroundOfSize:(CGSize)size {
    static UIImage *background;
    if (background && CGSizeEqualToSize(background.size, size)) return background;

    CGRect bounds = CGRectMake(0, 0, size.width, size.height);
    UIGraphicsBeginImageContextWithOptions(size, YES, 0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGFloat length = MAX(size.width, size.height);
    UIImage *linen = linenForLength(length);
    if (linen) {
        // Square on iPhone. The iPad's is narrower, and its sides don't match, so flip every other copy to hide the joins.
        CGFloat width = length * linen.size.width / linen.size.height;
        for (NSInteger i = 0; i * width < size.width; i++) {
            CGContextSaveGState(context);
            if (i % 2) {
                CGContextTranslateCTM(context, (2 * i + 1) * width, 0);
                CGContextScaleCTM(context, -1, 1);
            }
            [linen drawInRect:CGRectMake(i * width, 0, width, length)];
            CGContextRestoreGState(context);
        }
    } else {
        [[UIColor underPageBackgroundColor] setFill];
        CGContextFillRect(context, bounds);
    }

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
    [self dismissQuitAllSheet];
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
    CGFloat cardWidth = roundf(_size.width * cardScale());
    CGFloat cardHeight = cardWidth * areaHeight / _size.width;
    CGFloat pageWidth = cardWidth + kCardGap;
    CGFloat top = LSStatusBarHeight + roundf((areaHeight - cardHeight - kRowGap - LSIconRowHeight()) / 2);
    CGFloat iconTop = roundf(top + cardHeight + kRowGap);

    _iconRow = [[UIView alloc] initWithFrame:CGRectMake(roundf((_size.width - iconPitch()) / 2), iconTop,
                                                        iconPitch() * _apps.count, LSIconRowHeight())];
    [_content addSubview:_iconRow];

    _scroller = [[LSScrollView alloc] initWithFrame:CGRectMake((_size.width - pageWidth) / 2, top, pageWidth, cardHeight)];
    _scroller.contentSize = CGSizeMake(pageWidth * _apps.count, cardHeight);
    _scroller.decelerationRate = UIScrollViewDecelerationRateFast;
    _scroller.clipsToBounds = NO;
    _scroller.alwaysBounceHorizontal = YES;
    _scroller.showsHorizontalScrollIndicator = NO;
    _scroller.scrollsToTop = NO;
    [_content addSubview:_scroller];
    _content.scrollView = _scroller;
    [_content addGestureRecognizer:_scroller.panGestureRecognizer]; // swipe anywhere

    _swipedCard = nil;
    _swipe = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(cardSwiped:)];
    _swipe.maximumNumberOfTouches = 1;
    _swipe.delegate = self;
    [_content addGestureRecognizer:_swipe];
    [_scroller.panGestureRecognizer requireGestureRecognizerToFail:_swipe];

    // Last, so that a card zooming up goes behind it.
    UIStatusBar *statusBar = [[objc_getClass("UIStatusBar") alloc]
        initWithFrame:CGRectMake(0, 0, _size.width, LSStatusBarHeight)];
    [statusBar setOrientation:orientation];
    [statusBar requestStyle:UIStatusBarStyleBlackOpaque];
    statusBar.userInteractionEnabled = NO;
    [_content addSubview:statusBar];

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

- (CGRect)cardFrameForPage:(NSInteger)page {
    CGSize size = _scroller.bounds.size;
    return CGRectMake(page * size.width + kCardGap / 2, 0, size.width - kCardGap, size.height);
}

- (CGRect)iconFrameForPage:(NSInteger)page {
    return CGRectMake(page * iconPitch(), 0, iconPitch(), LSIconRowHeight());
}

- (void)loadPage:(NSInteger)page card:(BOOL)wantsCard {
    if (page < 0 || page >= (NSInteger)_apps.count) return;
    SBApplication *app = [self appAtPage:page];

    if (app && !_icons[@(page)]) {
        LSIconView *icon = [[LSIconView alloc] initWithFrame:[self iconFrameForPage:page]
                                                        icon:[[self iconForApp:app] getIconImage:2] name:[app displayName]];
        icon.tag = page;
        [icon addTarget:self action:@selector(pageTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_iconRow addSubview:icon];
        _icons[@(page)] = icon;
    }

    if (!wantsCard || _cards[@(page)]) return;
    LSCardView *card = [[LSCardView alloc] initWithFrame:[self cardFrameForPage:page]];
    card.tag = page;
    card.isAccessibilityElement = YES;
    card.accessibilityLabel = app ? [app displayName] : @"Home";
    [card addTarget:self action:@selector(pageTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_scroller addSubview:card];
    _cards[@(page)] = card;

    if (!app) {
        if (_homePicture) [card setHomePicture:_homePicture];
        return;
    }
    if (app == _frontApp && _liveView) {
        [card setLiveView:_liveView screenSize:_size portraitSize:_window.bounds.size angle:-_angle];
        return;
    }
    __weak LSCardView *weakCard = card;
    LSLoadThumbnail(app, CGSizeMake(_size.width, _size.height - LSStatusBarHeight),
                    ^BOOL { return weakCard.superview != nil; },
                    ^(UIImage *image) {
        // The card may have moved to another page since, if an app was quit.
        NSNumber *key = @(weakCard.tag);
        if (!image || !weakCard || _cards[key] != weakCard) return;
        _pictures[key] = image;
        [self showPictures];
    });
}

#pragma mark - Scrolling

- (void)moveIconRow {
    CGFloat progress = _scroller.contentOffset.x / _scroller.bounds.size.width;
    _iconRow.transform = CGAffineTransformMakeTranslation(-progress * iconPitch(), 0);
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

#pragma mark - Quitting apps

// Follows the card up. Other directions, and the Home screen's card if there are no apps, give a little and spring back.
- (void)cardSwiped:(UIPanGestureRecognizer *)swipe {
    LSCardView *card = _swipedCard;
    if (!card) return;
    CGFloat distance = [swipe translationInView:_content].y;
    BOOL isHome = ![self appAtPage:card.tag];
    BOOL canQuit = !isHome || _apps.count > 1;

    if (swipe.state == UIGestureRecognizerStateBegan || swipe.state == UIGestureRecognizerStateChanged) {
        card.transform = CGAffineTransformMakeTranslation(0, distance < 0 && canQuit ? distance : distance / 5);
        return;
    }
    _swipedCard = nil;
    CGFloat velocity = [swipe velocityInView:_content].y;
    BOOL farEnough = distance < -kQuitDistance * card.bounds.size.height && velocity < kQuitVelocity;
    BOOL quits = swipe.state == UIGestureRecognizerStateEnded && canQuit && distance < 0
        && (farEnough || velocity < -kQuitVelocity);
    if (quits && !isHome) {
        [self quitPage:card.tag];
        return;
    }
    if (quits) [self askToQuitAll];
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        card.transform = CGAffineTransformIdentity;
    } completion:NULL];
}

- (void)quitPage:(NSInteger)page {
    if (!_window || _closing || page < 0 || page >= (NSInteger)_apps.count) return;
    SBApplication *app = [self appAtPage:page];
    LSCardView *card = _cards[@(page)];
    if (!app || !card) return;

    UIView *content = _content;
    content.userInteractionEnabled = NO;
    [_scroller setContentOffset:_scroller.contentOffset animated:NO];
    [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        card.transform = CGAffineTransformMakeTranslation(0, -CGRectGetMaxY(_scroller.frame) - 20);
        [_icons[@(page)] setAlpha:0];
    } completion:^(BOOL finished) {
        // Quitting takes a moment, so it waits until nothing is moving.
        if (content != _content || _closing) {
            [self quitApp:app];
            return;
        }
        [self removePage:page completion:^{ [self quitApp:app]; }];
    }];
}

// The Home screen's card stands for everything.
- (void)askToQuitAll {
    if (!_window || _closing || _quitAllSheet || _apps.count < 2) return;
    _quitAllSheet = [[UIActionSheet alloc] initWithTitle:nil delegate:self cancelButtonTitle:@"Cancel"
                                  destructiveButtonTitle:@"Close All Apps" otherButtonTitles:nil];
    _quitAllSheet.actionSheetStyle = UIActionSheetStyleBlackTranslucent;
    [_quitAllSheet showInView:_content];
}

// Without an answer, because the switcher is going away or turning round.
- (void)dismissQuitAllSheet {
    UIActionSheet *sheet = _quitAllSheet;
    _quitAllSheet = nil;
    sheet.delegate = nil;
    [sheet dismissWithClickedButtonIndex:sheet.cancelButtonIndex animated:NO];
}

- (void)actionSheet:(UIActionSheet *)sheet clickedButtonAtIndex:(NSInteger)button {
    if (sheet != _quitAllSheet) return;
    _quitAllSheet = nil;
    if (button == sheet.destructiveButtonIndex) [self quitAll];
}

// The cards leave together, then the switcher closes to the Home screen. -removeNow quits the apps, as that takes a
// moment and the front app has to leave the screen first.
- (void)quitAll {
    if (!_window || _closing || _apps.count < 2) return;
    _appsToQuit = [_apps subarrayWithRange:NSMakeRange(1, _apps.count - 1)];

    UIView *content = _content;
    content.userInteractionEnabled = NO;
    [_scroller setContentOffset:_scroller.contentOffset animated:NO];
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        for (NSNumber *key in _cards) {
            if ([self appAtPage:[key integerValue]])
                [(LSCardView *)_cards[key] setTransform:CGAffineTransformMakeTranslation(0, -CGRectGetMaxY(_scroller.frame) - 20)];
        }
        [self setIconRowHidden:YES];
    } completion:^(BOOL finished) {
        if (content == _content) [self openPage:0];
    }];
}

static void closeGap(NSMutableDictionary *items, NSInteger page) {
    [items removeObjectForKey:@(page)];
    for (NSNumber *key in [[items allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        if ([key integerValue] < page) continue;
        items[@([key integerValue] - 1)] = items[key];
        [items removeObjectForKey:key];
    }
}

// Slides the other cards together.
- (void)removePage:(NSInteger)page completion:(void (^)(void))completion {
    if ([self appAtPage:page] == _frontApp) {
        _frontApp = nil;
        _liveView = nil;
    }
    [_cards[@(page)] removeFromSuperview];
    [_icons[@(page)] removeFromSuperview];
    [_apps removeObjectAtIndex:page];
    closeGap(_cards, page);
    closeGap(_icons, page);
    closeGap(_pictures, page);
    if (page < _page || _page == (NSInteger)_apps.count) _page--;

    UIView *content = _content;
    _scroller.delegate = nil;
    [UIView animateWithDuration:0.25 animations:^{
        for (NSNumber *key in _cards) {
            [_cards[key] setTag:[key integerValue]];
            [_cards[key] setFrame:[self cardFrameForPage:[key integerValue]]];
        }
        for (NSNumber *key in _icons) {
            [_icons[key] setTag:[key integerValue]];
            [_icons[key] setFrame:[self iconFrameForPage:[key integerValue]]];
        }
        _scroller.contentOffset = CGPointMake(_page * _scroller.bounds.size.width, 0);
        [self moveIconRow];
    } completion:^(BOOL finished) {
        if (content == _content) {
            _scroller.contentSize = CGSizeMake(_scroller.bounds.size.width * _apps.count, _scroller.bounds.size.height);
            _scroller.delegate = self;
            content.userInteractionEnabled = YES;
            [self stoppedMoving];
        }
        completion();
    }];
}

// What the stock switcher's quit button does.
- (void)quitApp:(SBApplication *)app {
    // Killing the app in front leaves a black screen, so go to the Home screen first, behind the switcher.
    // -appIsReady comes back here once that is done.
    if (app == [(SpringBoard *)[UIApplication sharedApplication] _accessibilityFrontMostApplication]) {
        _appToQuit = app;
        SBUIController *controller = [objc_getClass("SBUIController") sharedInstance];
        if (![controller _handleButtonEventToSuspendDisplays:YES displayWasSuspendedOut:NULL]) _appToQuit = nil;
        return;
    }
    LSDeleteSnapshot(app);
    [[objc_getClass("SBAppSwitcherController") sharedInstance] _removeApplicationFromRecents:app];
    if (![app isRunning]) return;

    // Web clips share a process, so it stays while another one is in use.
    if ([app isWebApplication]) {
        for (SBApplication *other in [[objc_getClass("SBApplicationController") sharedInstance] webApplications]) {
            if (other != app && [other hasBeenFrontmost]) {
                [app setHasBeenFrontmost:NO];
                return;
            }
        }
    }
    [app setDeactivationSetting:0x2 flag:NO];
    [app setDeactivationSetting:0x13 flag:YES];
    [app setHasBeenFrontmost:NO];

    void (*terminate)(NSString *, int, BOOL, NSString *) =
        dlsym(RTLD_DEFAULT, "BKSTerminateApplicationForReasonAndReportWithDescription");
    NSString *identifier = [app bundleIdentifier];
    if (!terminate || !identifier) return;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        terminate(identifier, 1, NO, @"killed from app switcher"); // 1 = the user asked
    });
}

#pragma mark - Gestures

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
    if (recognizer != _swipe) return YES;
    CGPoint velocity = [_swipe velocityInView:_content];
    return _swipedCard && !_scroller.dragging && !_scroller.decelerating && fabsf(velocity.y) > fabsf(velocity.x);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    if (recognizer == _swipe) {
        BOOL swiping = _swipe.state == UIGestureRecognizerStateBegan || _swipe.state == UIGestureRecognizerStateChanged;
        if (swiping || ![touch.view isKindOfClass:[LSCardView class]]) return NO;
        _swipedCard = (LSCardView *)touch.view;
        return YES;
    }
    return ![touch.view isKindOfClass:[UIControl class]];
}

- (void)backgroundTapped {
    [self close];
}

- (void)pageTapped:(UIControl *)control {
    if (!_scroller.decelerating) [self openPage:control.tag];
}

@end
