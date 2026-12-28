#import "LSThumbnail.h"
#import "SpringBoard6.h"
#import <ImageIO/ImageIO.h>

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
    static dispatch_queue_t queue; // one at a time
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.vusys.linenswitcher.thumbnails", NULL);
        // These devices have one or two cores, and scrolling needs them more.
        dispatch_set_target_queue(queue, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0));
    });

    // Full size on iPhone, so that a card stays sharp as it zooms up. That is too much memory on a Retina iPad.
    CGFloat screenScale = [UIScreen mainScreen].scale;
    CGFloat scale = [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad ? 1 : screenScale;

    NSString *folder = [app appSnapshotPath];
    dispatch_async(queue, ^{
        __block BOOL wanted;
        dispatch_sync(dispatch_get_main_queue(), ^{ wanted = stillWanted(); });
        if (!wanted) return;
        @autoreleasepool {
            UIImage *image = imageOfFile(newestSnapshot(folder), size, scale);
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
