#import "LSThumbnail.h"
#import "SpringBoard6.h"
#import <ImageIO/ImageIO.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

CGImageRef UICreateCGImageFromIOSurface(CFTypeRef surface);

// One at a time, so that loading a snapshot waits for it to be saved.
static dispatch_queue_t snapshotQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.vusys.linenswitcher.thumbnails", NULL);
        // These devices have one or two cores, and scrolling needs them more.
        dispatch_set_target_queue(queue, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0));
    });
    return queue;
}

static NSString *ownSnapshot(SBApplication *app) {
    NSString *caches = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES) objectAtIndex:0];
    NSString *folder = [caches stringByAppendingPathComponent:@"com.vusys.linenswitcher"];
    return [[folder stringByAppendingPathComponent:[app displayIdentifier]] stringByAppendingPathExtension:@"jpg"];
}

void LSSaveSnapshot(SBApplication *app) {
    UIView *view = [objc_getClass("SBUIController") _zoomViewWithIOSurfaceSnapshotOfApp:app includeStatusBar:NO
                                                                          includeBanner:NO];
    // Its first layer holds the picture, and the others round the corners.
    CGImageRef image = NULL;
    CGAffineTransform transform = CGAffineTransformIdentity;
    for (CALayer *layer in view.layer.sublayers) {
        CFTypeRef contents = (__bridge CFTypeRef)layer.contents;
        if (!contents) continue;
        image = CFGetTypeID(contents) == CGImageGetTypeID() ? CGImageRetain((CGImageRef)contents)
                                                            : UICreateCGImageFromIOSurface(contents);
        transform = layer.affineTransform;
        break;
    }
    if (!image) return;

    // Quarter turns clockwise. Its layer turns it to fit the portrait screen, as an iPad's is stored sideways. Then a
    // landscape app has to be turned upright.
    NSInteger turns = lroundf(atan2f(transform.b, transform.a) / M_PI_2);
    switch ([(SpringBoard *)[UIApplication sharedApplication] activeInterfaceOrientation]) {
        case UIInterfaceOrientationLandscapeLeft:      turns += 1; break;
        case UIInterfaceOrientationLandscapeRight:     turns += 3; break;
        case UIInterfaceOrientationPortraitUpsideDown: turns += 2; break;
        default: break;
    }
    static const UIImageOrientation orientations[] = {
        UIImageOrientationUp, UIImageOrientationRight, UIImageOrientationDown, UIImageOrientationLeft};
    UIImageOrientation turn = orientations[(turns + 4) % 4];
    NSString *path = ownSnapshot(app);
    dispatch_async(snapshotQueue(), ^{
        @autoreleasepool {
            UIImage *turned = [UIImage imageWithCGImage:image scale:1 orientation:turn];
            UIGraphicsBeginImageContextWithOptions(turned.size, YES, 1);
            [turned drawAtPoint:CGPointZero];
            NSData *data = UIImageJPEGRepresentation(UIGraphicsGetImageFromCurrentImageContext(), 0.85);
            UIGraphicsEndImageContext();
            CGImageRelease(image);
            [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                                      withIntermediateDirectories:YES attributes:nil error:NULL];
            [data writeToFile:path options:NSDataWritingAtomic error:NULL];
        }
    });
}

void LSDeleteSnapshot(SBApplication *app) {
    NSString *path = ownSnapshot(app);
    dispatch_async(snapshotQueue(), ^{ [[NSFileManager defaultManager] removeItemAtPath:path error:NULL]; });
}

// iOS saves one per orientation when an app leaves the screen. The newest is what it last looked like.
static NSString *newestSnapshot(NSString *folder) {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *newest = nil;
    NSDate *newestDate = nil;
    for (NSString *name in [files contentsOfDirectoryAtPath:folder error:NULL]) {
        if (![name hasPrefix:@"UIApplicationAutomaticSnapshotDefault"]) continue;
        NSString *path = [folder stringByAppendingPathComponent:name];
        NSDate *date = [[files attributesOfItemAtPath:path error:NULL] fileModificationDate];
        if (date && (!newestDate || [date compare:newestDate] == NSOrderedDescending)) {
            newest = path;
            newestDate = date;
        }
    }
    return newest;
}

static UIImage *imageOfFile(NSString *path, CGSize size, CGFloat scale) {
    if (!path) return nil;
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!source) return nil;
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    CFRelease(source);
    if (!image) return nil;

    // A picture of about the right shape fills the width, and any status bar goes off the top. Others are centred.
    CGFloat shape = (CGFloat)CGImageGetHeight(image) / CGImageGetWidth(image);
    CGRect rect = CGRectMake(0, size.height - size.width * shape, size.width, size.width * shape);
    if (fabsf(rect.size.height / size.height - 1) > 0.15) {
        CGFloat width = MIN(size.width, size.height / shape);
        rect = CGRectMake((size.width - width) / 2, (size.height - width * shape) / 2, width, width * shape);
    }

    // Drawing it here means the main thread never has to decode it.
    UIGraphicsBeginImageContextWithOptions(size, YES, scale);
    [[UIImage imageWithCGImage:image] drawInRect:rect];
    UIImage *result = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    CGImageRelease(image);
    return result;
}

static NSString *launchImage(SBApplication *app, CGFloat scale) {
    UIInterfaceOrientation imageOrientation = UIInterfaceOrientationPortrait;
    float imageScale = scale;
    return [app _defaultPNGPathForLaunchingOrientation:UIInterfaceOrientationPortrait scale:scale
                                      imageOrientation:&imageOrientation resultingScale:&imageScale];
}

void LSLoadThumbnail(SBApplication *app, CGSize size, BOOL (^stillWanted)(void), void (^completion)(UIImage *)) {
    // Full size on iPhone, so that a card stays sharp as it zooms up. That is too much memory on a Retina iPad.
    CGFloat screenScale = [UIScreen mainScreen].scale;
    CGFloat scale = [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad ? 1 : screenScale;

    NSString *folder = [app appSnapshotPath];
    NSString *own = ownSnapshot(app);
    dispatch_async(snapshotQueue(), ^{
        __block BOOL wanted;
        dispatch_sync(dispatch_get_main_queue(), ^{ wanted = stillWanted(); });
        if (!wanted) return;
        @autoreleasepool {
            UIImage *image = imageOfFile(own, size, scale) ?: imageOfFile(newestSnapshot(folder), size, scale);
            if (!image) {
                // Finding a launch image reads the app's bundle, which is slow enough to notice while scrolling.
                __block NSString *path;
                dispatch_sync(dispatch_get_main_queue(), ^{
                    path = launchImage(app, screenScale);
                });
                image = imageOfFile(path, size, scale);
            }
            dispatch_async(dispatch_get_main_queue(), ^{ completion(image); });
        }
    });
}
