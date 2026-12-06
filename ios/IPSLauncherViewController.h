#import <UIKit/UIKit.h>
#import <stdint.h>

@interface IPSLauncherViewController : UIViewController

- (id)initWithWifiPort:(uint16_t)wifiPort usbPort:(uint16_t)usbPort;
- (void)enterDisplayPerformanceMode;
- (void)exitDisplayPerformanceMode;

@end
