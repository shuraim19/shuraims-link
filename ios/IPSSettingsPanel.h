#import <UIKit/UIKit.h>

@class IPSSettingsPanel;

@protocol IPSSettingsPanelDelegate <NSObject>
- (void)settingsPanelDidChangeHost:(NSString *)host;
- (void)settingsPanelDidRequestReconnect;
- (void)settingsPanelDidSelectUSB:(BOOL)usb;
@optional
- (void)settingsPanelDidSelectProfile:(NSString *)profile;
- (void)settingsPanelDidSelectDisplayMode:(NSString *)displayMode;
- (void)settingsPanelDidSelectScale:(double)scale;
- (void)settingsPanelDidToggleAdaptive:(BOOL)adaptive;
- (void)settingsPanelDidToggleOverlayStats:(BOOL)enabled;
- (void)settingsPanelDidRequestLauncher;
- (void)settingsPanelDidRequestStopDisplay;
@end

@interface IPSSettingsPanel : UIView

@property (nonatomic, assign) id<IPSSettingsPanelDelegate> delegate;
@property (nonatomic, readonly) BOOL isOpen;

- (id)initWithHost:(NSString *)host;
- (void)presentInView:(UIView *)parent;
- (void)open;
- (void)close;
- (void)toggle;

- (void)setUSBSelected:(BOOL)usb;
- (void)setDisplayModeSelected:(NSString *)displayMode;
- (void)setProfileSelected:(NSString *)profile;
- (void)setScaleSelected:(double)scale;
- (void)setScaleFeedback:(NSString *)message isError:(BOOL)isError;
- (void)setDiscoveredHost:(NSString *)host name:(NSString *)name;

- (void)updateConnection:(NSString *)kind
                 drawFPS:(double)drawFPS
                  netFPS:(double)netFPS
                decodeMS:(double)decodeMS
                    mbps:(double)mbps
                 dropped:(NSUInteger)dropped
               frameSize:(CGSize)frameSize
                   codec:(NSString *)codec;

- (void)updateHostTelemetry:(NSString *)telemetry;

@end
