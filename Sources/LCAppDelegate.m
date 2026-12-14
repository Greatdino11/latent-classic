#import "LCAppDelegate.h"
#import "LCCameraViewController.h"
#import "LCDeveloper.h"
#import "LCLog.h"

@implementation LCAppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    [app setStatusBarHidden:YES withAnimation:UIStatusBarAnimationNone];
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[LCCameraViewController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}

- (void)applicationWillResignActive:(UIApplication *)app {
    LCLog(@"resign active");
    [[NSNotificationCenter defaultCenter] postNotificationName:@"LCPauseGL" object:nil];   // camera stops drawing
    [[LCDeveloper shared] pause];
}

- (void)applicationDidBecomeActive:(UIApplication *)app {
    LCLog(@"became active");
    [[LCDeveloper shared] resume];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"LCResumeGL" object:nil];
}
@end
