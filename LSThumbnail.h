#import <UIKit/UIKit.h>

@class SBApplication;

// Loads the app's last saved snapshot, or its launch image, ready to draw. `size` is the screen without its status bar.
// Calls back on the main thread, with nil if there is neither. `stillWanted` is asked on the main thread before any
// work is done.
void LSLoadThumbnail(SBApplication *app, CGSize size, BOOL (^stillWanted)(void), void (^completion)(UIImage *));
