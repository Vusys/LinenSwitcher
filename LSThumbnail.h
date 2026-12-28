#import <UIKit/UIKit.h>

@class SBApplication;

// Saves what the app looks like now, for LSLoadThumbnail to use later. iOS doesn't keep a snapshot of every app.
void LSSaveSnapshot(SBApplication *app);
void LSDeleteSnapshot(SBApplication *app);

// Loads our snapshot of the app, or iOS's, or its launch image, ready to draw. `size` is the screen without its status bar.
// Calls back on the main thread, with nil if there is neither. `stillWanted` is asked on the main thread before any
// work is done.
void LSLoadThumbnail(SBApplication *app, CGSize size, BOOL (^stillWanted)(void), void (^completion)(UIImage *));
