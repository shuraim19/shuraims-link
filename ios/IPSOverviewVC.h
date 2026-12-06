#import <UIKit/UIKit.h>

@protocol IPSOverviewDelegate <NSObject>
- (void)overviewRequestDisplayPopup;
- (void)overviewSelectModuleKey:(NSString *)key;
- (void)overviewRequestPairingPrompt;
@end

@interface IPSOverviewVC : UIViewController

@property (nonatomic, assign) id<IPSOverviewDelegate> overviewDelegate;

@end
