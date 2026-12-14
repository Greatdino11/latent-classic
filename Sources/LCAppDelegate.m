#import "LCAppDelegate.h"
#import "LCCameraViewController.h"

@implementation LCAppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    [app setStatusBarHidden:YES withAnimation:UIStatusBarAnimationNone];
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[LCCameraViewController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
