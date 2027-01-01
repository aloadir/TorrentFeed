#import "TFBackup.h"
#import "AFUI.h"
#import "TFSubtitles.h"
#import "AFStream.h"

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation AppDelegate
static UIImage *Icon(int kind) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(28, 28), NO, 0);
    [[UIColor blackColor] set];
    UIBezierPath *b = [UIBezierPath bezierPath]; b.lineWidth = 2; b.lineCapStyle = kCGLineCapRound;
    if (kind == AFTabHome) {
        [b moveToPoint:CGPointMake(2,13)]; [b addLineToPoint:CGPointMake(14,3)]; [b addLineToPoint:CGPointMake(26,13)];
        [b moveToPoint:CGPointMake(5,11)]; [b addLineToPoint:CGPointMake(5,25)]; [b addLineToPoint:CGPointMake(11,25)];
        [b addLineToPoint:CGPointMake(11,17)]; [b addLineToPoint:CGPointMake(17,17)]; [b addLineToPoint:CGPointMake(17,25)];
        [b addLineToPoint:CGPointMake(23,25)]; [b addLineToPoint:CGPointMake(23,11)];
    } else if (kind == AFTabSeries) for (int i = 0; i < 3; i++) {                       // list
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(3, 5 + i * 8, 3, 3)] fill];
        [b moveToPoint:CGPointMake(10, 6.5 + i * 8)]; [b addLineToPoint:CGPointMake(25, 6.5 + i * 8)];
    } else if (kind == AFTabSearch) {                                             // magnifier
        [b appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(4, 4, 14, 14)]];
        [b moveToPoint:CGPointMake(16.5, 16.5)]; [b addLineToPoint:CGPointMake(24, 24)];
    } else if (kind == AFTabStream) {                                             // screen with a play sign
        [b appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 5, 22, 18) cornerRadius:3]];
        UIBezierPath *p = [UIBezierPath bezierPath];
        [p moveToPoint:CGPointMake(11, 9.5)]; [p addLineToPoint:CGPointMake(19, 14)]; [p addLineToPoint:CGPointMake(11, 18.5)]; [p closePath]; [p fill];
    } else if (kind == AFTabHistory) {                                             // clock
        [b appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(3, 3, 22, 22)]];
        [b moveToPoint:CGPointMake(14, 8)]; [b addLineToPoint:CGPointMake(14, 14.5)]; [b addLineToPoint:CGPointMake(18.5, 17)];
    } else for (int i = 0; i < 3; i++) {                                // sliders
        CGFloat y = 6 + i * 8, x = i == 1 ? 8 : 18;
        [b moveToPoint:CGPointMake(3, y)]; [b addLineToPoint:CGPointMake(25, y)];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x - 3, y - 3, 6, 6)] fill];
    }
    [b stroke];
    UIImage *i = UIGraphicsGetImageFromCurrentImageContext(); UIGraphicsEndImageContext();
    return i;
}
- (void)build:(NSUInteger)tab {
    AFStyleBars();
    self.window.tintColor = AFTint(); self.window.backgroundColor = AFBack();
    NSMutableArray *a = [NSMutableArray array];
    int k = 0;
    for (UIViewController *v in @[ [TFHomeController new], [AFSeriesController new], [AFSearchController new],
                                 [AFStreamController new], [AFHistoryController new], [AFSettingsController new] ]) {
        UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:v];
        n.navigationBar.barStyle = AFBarStyle();   // decides the status bar color
        n.tabBarItem = [[UITabBarItem alloc] initWithTitle:v.title image:Icon(k) tag:k]; k++;
        [a addObject:n];
    }
    UITabBarController *t = [UITabBarController new];
    t.viewControllers = a; t.selectedIndex = tab;
    self.window.rootViewController = t;
    NSInteger n = [[AFStore shared] totalNew];
    [(UIViewController *)a[AFTabSeries] tabBarItem].badgeValue = n ? [NSString stringWithFormat:@"%ld", (long)n] : nil;
}
- (void)themeChanged { [self build:AFTabSettings]; }
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged) name:AFThemeChanged object:nil];
    TFRecoverBackup();
    TFInterfaceIndex();
    [self build:AFTabHome];
    TFSubtitleFolder();
    [self.window makeKeyAndVisible];
    [AFStream shared];                          // clears videos left behind by the last session
    return YES;
}
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary *)options {
    if (url.isFileURL && [url.pathExtension.lowercaseString isEqual:@"json"]) {
        TFOpenBackup(url);
        return YES;
    }
    if (!url.isFileURL || ![@[@"srt",@"vtt"] containsObject:url.pathExtension.lowercaseString]) return NO;
    NSString *folder = TFSubtitleFolder(), *name = url.lastPathComponent;
    NSString *dest = [folder stringByAppendingPathComponent:name];
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL ok = TFReadCaptions(url.path).count>0;
    if (ok && ![url.path isEqual:dest]) {
        if ([fm fileExistsAtPath:dest]) {
            name = [NSString stringWithFormat:@"%@-%@.%@",name.stringByDeletingPathExtension,NSUUID.UUID.UUIDString,url.pathExtension];
            dest = [folder stringByAppendingPathComponent:name];
        }
        ok = [fm copyItemAtPath:url.path toPath:dest error:NULL];
        NSString *inbox = [folder.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"Inbox"];
        if (ok && [url.path.stringByDeletingLastPathComponent isEqual:inbox]) [fm removeItemAtURL:url error:NULL];
    }
    AFToast(ok ? L(@"Imported. Open Subtitles → Choose file in the player.") : L(@"Import failed. Check the subtitle format and 2 MiB limit."));
    return ok;
}
- (void)applicationDidEnterBackground:(UIApplication *)app { [[AFStream shared] appDidLeave]; }
- (void)applicationWillEnterForeground:(UIApplication *)app { [[AFStream shared] appWillReturn]; }
- (void)applicationWillTerminate:(UIApplication *)app { [[AFStream shared] appWillEnd]; }
- (void)applicationDidBecomeActive:(UIApplication *)app { [[AFStore shared] refreshIfOld]; }
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class])); }
}
