#import "LSSwitcher.h"
#import "LSThumbnail.h"
#import "SpringBoard6.h"

%hook SBUIController

// Home double-press. SpringBoard's own checks run in here before it calls -activateSwitcher.
- (void)_toggleSwitcher {
    if ([LSSwitcher sharedSwitcher].showing) [[LSSwitcher sharedSwitcher] close];
    else %orig;
}

- (BOOL)activateSwitcher {
    if ([LSSwitcher sharedSwitcher].showing) return YES;
    if (!LSEnabled()) return %orig;
    if (![self _canActivateShowcaseIgnoringTouches:NO]) return NO;
    [[LSSwitcher sharedSwitcher] show];
    return YES;
}

// Home single press.
- (BOOL)clickedMenuButton {
    LSSwitcher *switcher = [LSSwitcher sharedSwitcher];
    if (switcher.showing && !switcher.closing) {
        [switcher close];
        return YES;
    }
    [switcher removeNow];
    return %orig;
}

// SpringBoard calls this itself when it opens an app or shows an alert, such as a phone call.
- (void)dismissSwitcherAnimated:(BOOL)animated {
    [[LSSwitcher sharedSwitcher] fadeOut];
    %orig;
}

- (void)activeInterfaceOrientationDidChangeToOrientation:(int)orientation willAnimateWithDuration:(double)duration fromOrientation:(int)from {
    %orig;
    [[LSSwitcher sharedSwitcher] orientationChanged];
}

%end

%hook SBApplication

// Apps opened some other way, such as by another app.
- (void)willActivate {
    %orig;
    [[LSSwitcher sharedSwitcher] fadeOut];
}

// The app is about to leave the screen. `eventsOnly` means that it stays there, such as behind an alert.
- (void)willDeactivateForEventsOnly:(BOOL)eventsOnly {
    if (!eventsOnly && self == [(SpringBoard *)[UIApplication sharedApplication] _accessibilityFrontMostApplication]
        && LSEnabled())
        LSSaveSnapshot(self);
    %orig;
}

%end

// SpringBoard's picture of the Home screen is always of the first page, so put the page we want there.
%hook SBFolder

- (NSArray *)lists {
    NSArray *lists = %orig;
    if (LSHomePageToDraw <= 0 || LSHomePageToDraw >= (NSInteger)lists.count) return lists;
    NSMutableArray *moved = [lists mutableCopy];
    [moved exchangeObjectAtIndex:0 withObjectAtIndex:LSHomePageToDraw];
    return moved;
}

%end

%hook SBIconListPageControl

- (void)setCurrentPage:(NSInteger)page {
    %orig(page + LSHomePageToDraw);
}

%end

%hook SBToAppWorkspaceTransaction

- (void)_transactionComplete {
    %orig;
    [[LSSwitcher sharedSwitcher] appIsReady];
}

%end

%hook SBAwayController

- (void)lock {
    [[LSSwitcher sharedSwitcher] removeNow];
    %orig;
}

%end

#if LS_DEBUG

// Test builds only: do what /tmp/linen-command says, so that the switcher can be driven over SSH.
@interface SBAwayController : NSObject
+ (instancetype)sharedAwayController;
- (void)unlockWithSound:(BOOL)sound;
- (void)lock;
@end


@interface SBIconController (LSDebug)
- (void)scrollToIconListAtIndex:(int)index animate:(BOOL)animate;
@end

@interface SpringBoard (LSDebug)
- (void)resetIdleTimerAndUndim;
@end

@interface LSDebug : NSObject
@end

@implementation LSDebug
+ (void)poll {
    NSString *path = @"/tmp/linen-command";
    NSString *command = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    if (!command.length) return;
    [@"" writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    NSArray *words = [[command stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
        componentsSeparatedByString:@" "];
    NSInteger number = words.count > 1 ? [words[1] integerValue] : 0;
    SBUIController *controller = [%c(SBUIController) sharedInstance];
    if ([words[0] isEqual:@"unlock"]) {
        [(SpringBoard *)[UIApplication sharedApplication] resetIdleTimerAndUndim];
        [[%c(SBAwayController) sharedAwayController] unlockWithSound:NO];
        [UIApplication sharedApplication].idleTimerDisabled = YES;
    }
    if ([words[0] isEqual:@"app"]) {
        SBIconModel *model = [(SBIconController *)[%c(SBIconController) sharedInstance] model];
        [[model applicationIconForDisplayIdentifier:words[1]] launchFromViewSwitcher];
    }
    if ([words[0] isEqual:@"page"]) [[%c(SBIconController) sharedInstance] scrollToIconListAtIndex:number animate:NO];
    if ([words[0] isEqual:@"lock"]) [[%c(SBAwayController) sharedAwayController] lock];
    if ([words[0] isEqual:@"double"]) [controller _toggleSwitcher];
    if ([words[0] isEqual:@"home"]) [controller clickedMenuButton];
    if ([words[0] isEqual:@"open"]) [[LSSwitcher sharedSwitcher] openPage:number];
    if ([words[0] isEqual:@"quit"]) [[LSSwitcher sharedSwitcher] quitPage:number];
    if ([words[0] isEqual:@"ask"]) [[LSSwitcher sharedSwitcher] askToQuitAll];
    if ([words[0] isEqual:@"quitall"]) [[LSSwitcher sharedSwitcher] quitAll];
    if ([words[0] isEqual:@"scroll"]) [[LSSwitcher sharedSwitcher] scrollToPage:number];
}
@end

#endif

%ctor {
    %init;
#if LS_DEBUG
    [NSTimer scheduledTimerWithTimeInterval:0.05 target:[LSDebug class] selector:@selector(poll) userInfo:nil repeats:YES];
#endif
}
