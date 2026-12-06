#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, RoyalIconType) {
    RoyalIconOverview = 0,
    RoyalIconDisplay,
    RoyalIconDisplayExtend,
    RoyalIconDisplayMirror,
    RoyalIconControlDeck,
    RoyalIconDashboard,
    RoyalIconDevHub,
    RoyalIconTerminal,
    RoyalIconNetworkLab,
    RoyalIconTrackpad,
    RoyalIconCamera,
    RoyalIconCalculator,
    RoyalIconPomodoro,
    RoyalIconLinkMonogram,
    RoyalIconSoundOn,
    RoyalIconSoundOff,
    RoyalIconMenu,
    RoyalIconClose,
    RoyalIconRefresh,
    RoyalIconExpand,
    RoyalIconChevronRight,
    RoyalIconPlus,
    RoyalIconPower,
    RoyalIconPlayPause,
    RoyalIconReset,
    RoyalIconSpotify
};

@interface RoyalIcon : NSObject

+ (UIImage *)icon:(RoyalIconType)type size:(CGFloat)ptSize color:(UIColor *)color;
+ (UIImageView *)iconView:(RoyalIconType)type size:(CGFloat)ptSize color:(UIColor *)color;

@end
