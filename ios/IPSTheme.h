#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "RoyalTheme.h"

@interface IPSTheme : NSObject

+ (UIColor *)bgPrimary;
+ (UIColor *)bgCard;
+ (UIColor *)bgElevated;
+ (UIColor *)borderSubtle;
+ (UIColor *)textPrimary;
+ (UIColor *)textSecondary;
+ (UIColor *)accentBlue;
+ (UIColor *)accentCyan;
+ (UIColor *)accentGreen;
+ (UIColor *)accentAmber;
+ (UIColor *)accentRed;
+ (UIColor *)accentPurple;

+ (UIView *)cardWithFrame:(CGRect)frame;
+ (UIButton *)buttonWithTitle:(NSString *)title color:(UIColor *)color frame:(CGRect)frame;
+ (UILabel *)labelWithFrame:(CGRect)frame fontSize:(CGFloat)size bold:(BOOL)bold color:(UIColor *)color;
+ (UITextField *)textFieldWithFrame:(CGRect)frame placeholder:(NSString *)placeholder;

+ (NSString *)sha256Hex:(NSData *)data;
+ (NSString *)base64Encode:(NSData *)data;
+ (NSData *)base64Decode:(NSString *)str;
+ (NSString *)formatBytes:(uint64_t)bytes;
+ (NSString *)documentsPath:(NSString *)filename;

@end
