#import <UIKit/UIKit.h>
#import "IPSLauncherViewController.h"
#import "IPSHubClient.h"
#import "RoyalTheme.h"

static const uint16_t kPort = 8765;
static const uint16_t kUSBPort = 8766;

@interface IPSAppDelegate : NSObject <UIApplicationDelegate>
@property (nonatomic, retain) UIWindow *window;
@end

@implementation IPSAppDelegate {
    UINavigationController *_nav;
}
@synthesize window = _window;

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    (void)options;
    application.idleTimerDisabled = YES;
    [application setStatusBarHidden:YES withAnimation:UIStatusBarAnimationNone];

    [[IPSHubClient shared] start];

    self.window = [[[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]] autorelease];
    self.window.backgroundColor = [RoyalTheme bgIvory];

    IPSLauncherViewController *launcher = [[IPSLauncherViewController alloc] initWithWifiPort:kPort usbPort:kUSBPort];
    _nav = [[UINavigationController alloc] initWithRootViewController:launcher];
    [launcher release];

    _nav.navigationBar.barStyle = UIBarStyleDefault;
    _nav.navigationBar.translucent = NO;
    _nav.navigationBar.tintColor = [RoyalTheme accentGoldDeep];
    if ([_nav.navigationBar respondsToSelector:@selector(setBarTintColor:)]) {
        [_nav.navigationBar performSelector:@selector(setBarTintColor:) withObject:[RoyalTheme bgChampagne]];
        [_nav.navigationBar setTitleTextAttributes:[NSDictionary dictionaryWithObject:[RoyalTheme textPrimary] forKey:UITextAttributeTextColor]];
    }

    self.window.rootViewController = _nav;
    [self.window makeKeyAndVisible];
    return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    application.idleTimerDisabled = YES;
}

- (void)dealloc {
    [[IPSHubClient shared] stop];
    [_nav release];
    [_window release];
    [super dealloc];
}

@end

int main(int argc, char *argv[]) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    int ret = UIApplicationMain(argc, argv, nil, @"IPSAppDelegate");
    [pool release];
    return ret;
}
