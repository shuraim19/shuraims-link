#import <UIKit/UIKit.h>
#import "RoyalTheme.h"

@class RoyalDock;

@protocol RoyalDockDelegate <NSObject>
- (void)royalDock:(RoyalDock *)dock didSelectKey:(NSString *)key;
@end

@interface RoyalDock : RoyalGlassView

@property (nonatomic, assign) id<RoyalDockDelegate> delegate;

- (id)initWithFrame:(CGRect)frame;
- (void)setActiveKey:(NSString *)key;
- (CGSize)preferredSizeForContainerWidth:(CGFloat)width;

@end
