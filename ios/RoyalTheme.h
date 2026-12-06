#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "RoyalIcon.h"

typedef NS_ENUM(NSInteger, RoyalButtonStyle) {
    RoyalButtonStylePrimaryGold = 0,
    RoyalButtonStyleGlass,
    RoyalButtonStyleEspresso,
    RoyalButtonStyleChampagne,
    RoyalButtonStyleDanger,
    RoyalButtonStyleQuiet
};

typedef NS_ENUM(NSInteger, RoyalGlassStyle) {
    RoyalGlassStylePanel = 0,
    RoyalGlassStyleCard,
    RoyalGlassStyleElevated,
    RoyalGlassStyleDock,
    RoyalGlassStyleEspresso
};

@interface RoyalTheme : NSObject

// Royal Beige / Espresso / Antique Gold Palette
+ (UIColor *)bgIvory;             // #FAF8F2
+ (UIColor *)bgRoyalBeige;        // #F5EFE5
+ (UIColor *)bgChampagne;         // #EAE4D7
+ (UIColor *)bgGlassFill;         // #FAF6EE alpha 0.88
+ (UIColor *)bgGlassElevated;     // #FFFDF9 alpha 0.94
+ (UIColor *)bgEspresso;          // #1A1816
+ (UIColor *)bgWalnut;            // #241B16
+ (UIColor *)bgTerminal;          // #1E1713

+ (UIColor *)textPrimary;         // #1A1816
+ (UIColor *)textSecondary;       // #5E5448
+ (UIColor *)textTertiary;        // #8C7F6E
+ (UIColor *)textOnDark;          // #FAF8F2
+ (UIColor *)textOnGold;          // #FFFDF8

+ (UIColor *)accentGold;          // #B88B4A
+ (UIColor *)accentGoldDeep;      // #8F6B34
+ (UIColor *)accentChampagne;     // #D5BFA0

+ (UIColor *)borderGold;          // #B88B4A alpha 0.28
+ (UIColor *)borderGoldStrong;    // #8F6B34 alpha 0.55
+ (UIColor *)borderPearl;         // #FFFFFF alpha 0.82
+ (UIColor *)borderSubtle;        // #241B16 alpha 0.11

+ (UIColor *)statusConnected;     // #2E7D4F
+ (UIColor *)statusWarning;       // #B87A1F
+ (UIColor *)statusDanger;        // #9E342D
+ (UIColor *)statusNeutral;       // #8C7F6E

// Typography (Native iOS 6-10 Serif, Clean UI Sans, Tabular Monospace)
+ (UIFont *)fontSerifDisplay:(CGFloat)size;
+ (UIFont *)fontSerifTitle:(CGFloat)size;
+ (UIFont *)fontUISemibold:(CGFloat)size;
+ (UIFont *)fontUIRegular:(CGFloat)size;
+ (UIFont *)fontMono:(CGFloat)size;
+ (UIFont *)fontMonoBold:(CGFloat)size;

// Reduce Motion & Timing
+ (BOOL)reduceMotionEnabled;
+ (NSTimeInterval)duration:(NSTimeInterval)normalSeconds;

// Layout Helpers
+ (UITextField *)textFieldWithFrame:(CGRect)frame placeholder:(NSString *)placeholder;
+ (UILabel *)eyebrowLabelWithFrame:(CGRect)frame text:(NSString *)text;
+ (UILabel *)labelWithFrame:(CGRect)frame font:(UIFont *)font color:(UIColor *)color;

@end

@interface RoyalGlassView : UIView {
@private
    CAGradientLayer *_glassGradient;
    CALayer *_pearlTopRim;
    RoyalGlassStyle _glassStyle;
    CGFloat _cornerRadius;
}
@property (nonatomic, assign) RoyalGlassStyle glassStyle;
@property (nonatomic, assign) CGFloat cornerRadius;
- (id)initWithFrame:(CGRect)frame style:(RoyalGlassStyle)style;
- (void)setActiveHighlight:(BOOL)active;
@end

@interface RoyalBackdropView : UIImageView
- (void)updateForBounds:(CGRect)bounds;
- (void)releaseTexture;
@end

@interface RoyalButton : UIButton {
@private
    RoyalButtonStyle _royalStyle;
    UIImageView *_iconView;
    UIColor *_normalBg;
    UIColor *_pressedBg;
}
+ (id)buttonWithTitle:(NSString *)title
                style:(RoyalButtonStyle)style
                frame:(CGRect)frame;
+ (id)buttonWithTitle:(NSString *)title
                 icon:(RoyalIconType)icon
                style:(RoyalButtonStyle)style
                frame:(CGRect)frame;
- (void)applyRoyalStyle:(RoyalButtonStyle)style;
- (void)setIcon:(RoyalIconType)icon;
@end

@interface RoyalStatusPill : UIView {
@private
    UIView *_dotView;
    UILabel *_textLabel;
    CALayer *_pearlRim;
}
- (void)setStatusText:(NSString *)text color:(UIColor *)color online:(BOOL)online;
@end

@interface RoyalSoundFeedback : NSObject
+ (BOOL)isEnabled;
+ (void)setEnabled:(BOOL)enabled;
+ (void)playTap;
+ (void)playConfirm;
+ (void)playChime;
@end
