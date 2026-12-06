#import <UIKit/UIKit.h>
#import "RoyalTheme.h"

@class RoyalDisplayPopup;

@protocol RoyalDisplayPopupDelegate <NSObject>
- (void)displayPopup:(RoyalDisplayPopup *)popup didSelectMode:(NSString *)mode; // @"extend" or @"mirror"
- (void)displayPopupDidCancel:(RoyalDisplayPopup *)popup;
@end

@interface RoyalDisplayPopup : UIView

+ (RoyalDisplayPopup *)showInView:(UIView *)parentView delegate:(id<RoyalDisplayPopupDelegate>)delegate;
- (void)dismissAnimated:(BOOL)animated;

@end
