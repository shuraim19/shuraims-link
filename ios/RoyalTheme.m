#import "RoyalTheme.h"
#import <AudioToolbox/AudioToolbox.h>
#import <dlfcn.h>

extern NSString * const LINKRoyalSoundDefaultsKey;
NSString * const LINKRoyalSoundDefaultsKey = @"LINKRoyalSoundEnabled";

@implementation RoyalTheme

+ (UIColor *)bgIvory         { return [UIColor colorWithRed:0.980 green:0.973 blue:0.949 alpha:1.0]; } // #FAF8F2
+ (UIColor *)bgRoyalBeige    { return [UIColor colorWithRed:0.961 green:0.937 blue:0.898 alpha:1.0]; } // #F5EFE5
+ (UIColor *)bgChampagne     { return [UIColor colorWithRed:0.918 green:0.894 blue:0.843 alpha:1.0]; } // #EAE4D7
+ (UIColor *)bgGlassFill     { return [UIColor colorWithRed:0.980 green:0.965 blue:0.933 alpha:0.88]; } // #FAF6EE 88%
+ (UIColor *)bgGlassElevated { return [UIColor colorWithRed:1.000 green:0.992 blue:0.976 alpha:0.94]; } // #FFFDF9 94%
+ (UIColor *)bgEspresso      { return [UIColor colorWithRed:0.102 green:0.094 blue:0.086 alpha:1.0]; } // #1A1816
+ (UIColor *)bgWalnut        { return [UIColor colorWithRed:0.141 green:0.106 blue:0.086 alpha:1.0]; } // #241B16
+ (UIColor *)bgTerminal      { return [UIColor colorWithRed:0.118 green:0.090 blue:0.075 alpha:1.0]; } // #1E1713

+ (UIColor *)textPrimary     { return [UIColor colorWithRed:0.102 green:0.094 blue:0.086 alpha:1.0]; } // #1A1816
+ (UIColor *)textSecondary   { return [UIColor colorWithRed:0.369 green:0.329 blue:0.282 alpha:1.0]; } // #5E5448
+ (UIColor *)textTertiary    { return [UIColor colorWithRed:0.549 green:0.498 blue:0.431 alpha:1.0]; } // #8C7F6E
+ (UIColor *)textOnDark      { return [UIColor colorWithRed:0.980 green:0.973 blue:0.949 alpha:1.0]; } // #FAF8F2
+ (UIColor *)textOnGold      { return [UIColor colorWithRed:1.000 green:0.992 blue:0.973 alpha:1.0]; } // #FFFDF8

+ (UIColor *)accentGold      { return [UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:1.0]; } // #B88B4A
+ (UIColor *)accentGoldDeep  { return [UIColor colorWithRed:0.561 green:0.420 blue:0.204 alpha:1.0]; } // #8F6B34
+ (UIColor *)accentChampagne { return [UIColor colorWithRed:0.835 green:0.749 blue:0.627 alpha:1.0]; } // #D5BFA0

+ (UIColor *)borderGold      { return [UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:0.28]; }
+ (UIColor *)borderGoldStrong{ return [UIColor colorWithRed:0.561 green:0.420 blue:0.204 alpha:0.55]; }
+ (UIColor *)borderPearl     { return [UIColor colorWithWhite:1.0 alpha:0.84]; }
+ (UIColor *)borderSubtle    { return [UIColor colorWithRed:0.141 green:0.106 blue:0.086 alpha:0.11]; }

+ (UIColor *)statusConnected { return [UIColor colorWithRed:0.180 green:0.490 blue:0.310 alpha:1.0]; } // #2E7D4F
+ (UIColor *)statusWarning   { return [UIColor colorWithRed:0.722 green:0.478 blue:0.122 alpha:1.0]; } // #B87A1F
+ (UIColor *)statusDanger    { return [UIColor colorWithRed:0.620 green:0.204 blue:0.176 alpha:1.0]; } // #9E342D
+ (UIColor *)statusNeutral   { return [UIColor colorWithRed:0.549 green:0.498 blue:0.431 alpha:1.0]; } // #8C7F6E

+ (UIFont *)fontSerifDisplay:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"Baskerville-SemiBold" size:size];
    if (!f) f = [UIFont fontWithName:@"Georgia-Bold" size:size];
    return f ? f : [UIFont boldSystemFontOfSize:size];
}

+ (UIFont *)fontSerifTitle:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"Baskerville" size:size];
    if (!f) f = [UIFont fontWithName:@"Georgia" size:size];
    return f ? f : [UIFont systemFontOfSize:size];
}

+ (UIFont *)fontUISemibold:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue-Medium" size:size];
    if (!f) f = [UIFont boldSystemFontOfSize:size];
    return f;
}

+ (UIFont *)fontUIRegular:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"HelveticaNeue" size:size];
    if (!f) f = [UIFont systemFontOfSize:size];
    return f;
}

+ (UIFont *)fontMono:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"Menlo-Regular" size:size];
    if (!f) f = [UIFont fontWithName:@"CourierNewPSMT" size:size];
    return f ? f : [UIFont systemFontOfSize:size];
}

+ (UIFont *)fontMonoBold:(CGFloat)size {
    UIFont *f = [UIFont fontWithName:@"Menlo-Bold" size:size];
    if (!f) f = [UIFont fontWithName:@"CourierNewPS-BoldMT" size:size];
    return f ? f : [UIFont boldSystemFontOfSize:size];
}

+ (BOOL)reduceMotionEnabled {
    typedef BOOL (*ReduceMotionFn)(void);
    static ReduceMotionFn fn = NULL;
    static BOOL lookedUp = NO;
    if (!lookedUp) {
        fn = (ReduceMotionFn)dlsym(RTLD_DEFAULT, "UIAccessibilityIsReduceMotionEnabled");
        lookedUp = YES;
    }
    return fn ? fn() : NO;
}

+ (NSTimeInterval)duration:(NSTimeInterval)normalSeconds {
    return [self reduceMotionEnabled] ? 0.0 : normalSeconds;
}

+ (UITextField *)textFieldWithFrame:(CGRect)frame placeholder:(NSString *)placeholder {
    UITextField *tf = [[UITextField alloc] initWithFrame:frame];
    tf.backgroundColor = [UIColor colorWithRed:1.0 green:0.996 blue:0.985 alpha:0.92];
    tf.textColor = [self textPrimary];
    tf.font = [self fontUIRegular:14];
    tf.placeholder = placeholder;
    tf.borderStyle = UITextBorderStyleNone;
    tf.layer.cornerRadius = 10.0;
    tf.layer.borderWidth = 1.0;
    tf.layer.borderColor = [self borderGold].CGColor;
    tf.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    UIView *pad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 10)];
    tf.leftView = pad;
    tf.leftViewMode = UITextFieldViewModeAlways;
    [pad release];
    return [tf autorelease];
}

+ (UILabel *)eyebrowLabelWithFrame:(CGRect)frame text:(NSString *)text {
    UILabel *l = [[UILabel alloc] initWithFrame:frame];
    l.backgroundColor = [UIColor clearColor];
    l.font = [self fontUISemibold:10];
    l.textColor = [self accentGoldDeep];
    l.text = text ? [text uppercaseString] : @"";
    return [l autorelease];
}

+ (UILabel *)labelWithFrame:(CGRect)frame font:(UIFont *)font color:(UIColor *)color {
    UILabel *l = [[UILabel alloc] initWithFrame:frame];
    l.backgroundColor = [UIColor clearColor];
    l.font = font ? font : [self fontUIRegular:14];
    l.textColor = color ? color : [self textPrimary];
    return [l autorelease];
}

@end

#pragma mark - RoyalGlassView

@implementation RoyalGlassView
@synthesize glassStyle = _glassStyle, cornerRadius = _cornerRadius;

- (id)initWithFrame:(CGRect)frame {
    return [self initWithFrame:frame style:RoyalGlassStyleCard];
}

- (id)initWithFrame:(CGRect)frame style:(RoyalGlassStyle)style {
    self = [super initWithFrame:frame];
    if (self) {
        _glassStyle = style;
        _cornerRadius = (style == RoyalGlassStyleDock) ? 26.0 : (style == RoyalGlassStyleElevated ? 18.0 : 14.0);
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = NO;

        CGFloat rs = [[UIScreen mainScreen] scale];
        if (rs < 1.0) rs = 1.0;

        _glassGradient = [[CAGradientLayer alloc] init];
        _glassGradient.cornerRadius = _cornerRadius;
        _glassGradient.masksToBounds = YES;
        _glassGradient.contentsScale = rs;
        [self.layer insertSublayer:_glassGradient atIndex:0];

        _pearlTopRim = [[CALayer alloc] init];
        _pearlTopRim.contentsScale = rs;
        [self.layer addSublayer:_pearlTopRim];

        [self applyStyleAppearance];
    }
    return self;
}

- (void)dealloc {
    [_glassGradient release];
    [_pearlTopRim release];
    [super dealloc];
}

- (void)setGlassStyle:(RoyalGlassStyle)glassStyle {
    _glassStyle = glassStyle;
    [self applyStyleAppearance];
}

- (void)setCornerRadius:(CGFloat)cornerRadius {
    _cornerRadius = cornerRadius;
    _glassGradient.cornerRadius = cornerRadius;
    self.layer.cornerRadius = cornerRadius;
    [self setNeedsLayout];
}

- (void)applyStyleAppearance {
    self.layer.cornerRadius = _cornerRadius;
    if (_glassStyle == RoyalGlassStyleEspresso) {
        _glassGradient.colors = [NSArray arrayWithObjects:
            (id)[UIColor colorWithRed:0.145 green:0.114 blue:0.094 alpha:0.98].CGColor,
            (id)[UIColor colorWithRed:0.098 green:0.086 blue:0.078 alpha:0.98].CGColor,
            nil];
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:0.35].CGColor;
        _pearlTopRim.backgroundColor = [UIColor colorWithRed:0.835 green:0.749 blue:0.627 alpha:0.22].CGColor;
        self.layer.shadowOpacity = 0.0;
    } else if (_glassStyle == RoyalGlassStylePanel) {
        _glassGradient.colors = [NSArray arrayWithObjects:
            (id)[UIColor colorWithRed:0.969 green:0.953 blue:0.922 alpha:0.94].CGColor,
            (id)[UIColor colorWithRed:0.933 green:0.910 blue:0.863 alpha:0.92].CGColor,
            nil];
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [RoyalTheme borderGold].CGColor;
        _pearlTopRim.backgroundColor = [RoyalTheme borderPearl].CGColor;
        self.layer.shadowOpacity = 0.0;
    } else if (_glassStyle == RoyalGlassStyleDock || _glassStyle == RoyalGlassStyleElevated) {
        _glassGradient.colors = [NSArray arrayWithObjects:
            (id)[UIColor colorWithRed:1.000 green:0.996 blue:0.988 alpha:0.96].CGColor,
            (id)[UIColor colorWithRed:0.957 green:0.937 blue:0.898 alpha:0.94].CGColor,
            nil];
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:0.34].CGColor;
        _pearlTopRim.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.95].CGColor;
        self.layer.shadowColor = [RoyalTheme bgEspresso].CGColor;
        self.layer.shadowOpacity = (_glassStyle == RoyalGlassStyleDock) ? 0.08 : 0.10;
        self.layer.shadowOffset = CGSizeMake(0, 4);
        self.layer.shadowRadius = (_glassStyle == RoyalGlassStyleDock) ? 8.0 : 10.0;
    } else {
        // Card: zero offscreen shadow overhead for smooth scrolling on SGX554MP4
        _glassGradient.colors = [NSArray arrayWithObjects:
            (id)[UIColor colorWithRed:0.996 green:0.988 blue:0.973 alpha:0.95].CGColor,
            (id)[UIColor colorWithRed:0.961 green:0.937 blue:0.894 alpha:0.92].CGColor,
            nil];
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [RoyalTheme borderGold].CGColor;
        _pearlTopRim.backgroundColor = [RoyalTheme borderPearl].CGColor;
        self.layer.shadowOpacity = 0.0;
    }
}

- (void)setActiveHighlight:(BOOL)active {
    if (active) {
        self.layer.borderColor = [RoyalTheme accentGold].CGColor;
        self.layer.borderWidth = 1.5;
    } else {
        self.layer.borderWidth = 1.0;
        [self applyStyleAppearance];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _glassGradient.frame = self.bounds;
    _glassGradient.cornerRadius = _cornerRadius;
    CGFloat inset = MIN(_cornerRadius, self.bounds.size.width * 0.25);
    CGFloat rs = [[UIScreen mainScreen] scale];
    CGFloat rimH = (rs >= 2.0) ? 0.5 : 1.0;
    _pearlTopRim.frame = CGRectMake(inset, 0.5, MAX(0, self.bounds.size.width - inset * 2.0), rimH);
    if (self.layer.shadowOpacity > 0.0 && self.bounds.size.width > 0 && self.bounds.size.height > 0) {
        self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:_cornerRadius].CGPath;
    }
    [CATransaction commit];
}

@end

#pragma mark - RoyalBackdropView

@implementation RoyalBackdropView {
    NSString *_loadedName;
}

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [RoyalTheme bgIvory];
        self.opaque = YES;
        self.contentMode = UIViewContentModeScaleAspectFill;
        self.clipsToBounds = YES;
        self.userInteractionEnabled = NO;
        [self updateForBounds:frame];
    }
    return self;
}

- (void)dealloc {
    [_loadedName release];
    [super dealloc];
}

- (void)updateForBounds:(CGRect)bounds {
    BOOL landscape = (bounds.size.width >= bounds.size.height);
    NSString *name = landscape ? @"RoyalBgLandscape" : @"RoyalBgPortrait";
    if ([_loadedName isEqualToString:name] && self.image != nil) return;
    // imageWithContentsOfFile bypasses system-wide UIImage cache so releaseTexture frees VRAM/RAM immediately
    NSString *p = [[NSBundle mainBundle] pathForResource:name ofType:@"png"];
    UIImage *img = p ? [UIImage imageWithContentsOfFile:p] : [UIImage imageNamed:name];
    if (img) {
        self.image = img;
        [_loadedName release];
        _loadedName = [name copy];
    }
}

- (void)releaseTexture {
    self.image = nil;
    [_loadedName release];
    _loadedName = nil;
}

@end

#pragma mark - RoyalButton

@implementation RoyalButton

+ (id)buttonWithTitle:(NSString *)title style:(RoyalButtonStyle)style frame:(CGRect)frame {
    RoyalButton *btn = [RoyalButton buttonWithType:UIButtonTypeCustom];
    btn.frame = frame;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn applyRoyalStyle:style];
    [btn setupTactileHandlers];
    return btn;
}

+ (id)buttonWithTitle:(NSString *)title icon:(RoyalIconType)icon style:(RoyalButtonStyle)style frame:(CGRect)frame {
    RoyalButton *btn = [self buttonWithTitle:title style:style frame:frame];
    [btn setIcon:icon];
    return btn;
}

- (void)dealloc {
    [_normalBg release];
    [_pressedBg release];
    [super dealloc];
}

- (void)setupTactileHandlers {
    self.titleLabel.font = [RoyalTheme fontUISemibold:13.5];
    self.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.titleLabel.minimumScaleFactor = 0.72;
    self.layer.cornerRadius = 11.0;
    [self addTarget:self action:@selector(royalTouchDown) forControlEvents:UIControlEventTouchDown];
    [self addTarget:self action:@selector(royalTouchUp)
   forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
}

- (void)applyRoyalStyle:(RoyalButtonStyle)style {
    _royalStyle = style;
    [_normalBg release]; _normalBg = nil;
    [_pressedBg release]; _pressedBg = nil;

    UIColor *titleColor = [RoyalTheme textPrimary];
    UIColor *borderColor = [RoyalTheme borderGold];
    CGFloat bw = 1.0;

    switch (style) {
        case RoyalButtonStylePrimaryGold:
            _normalBg = [[RoyalTheme accentGold] retain];
            _pressedBg = [[RoyalTheme accentGoldDeep] retain];
            titleColor = [RoyalTheme textOnGold];
            borderColor = [RoyalTheme accentGoldDeep];
            break;
        case RoyalButtonStyleEspresso:
            _normalBg = [[RoyalTheme bgEspresso] retain];
            _pressedBg = [[RoyalTheme bgWalnut] retain];
            titleColor = [RoyalTheme textOnDark];
            borderColor = [RoyalTheme borderGoldStrong];
            break;
        case RoyalButtonStyleChampagne:
            _normalBg = [[RoyalTheme bgChampagne] retain];
            _pressedBg = [[RoyalTheme accentChampagne] retain];
            titleColor = [RoyalTheme textPrimary];
            borderColor = [RoyalTheme borderGold];
            break;
        case RoyalButtonStyleDanger:
            _normalBg = [[UIColor colorWithRed:0.620 green:0.204 blue:0.176 alpha:0.12] retain];
            _pressedBg = [[UIColor colorWithRed:0.620 green:0.204 blue:0.176 alpha:0.24] retain];
            titleColor = [RoyalTheme statusDanger];
            borderColor = [UIColor colorWithRed:0.620 green:0.204 blue:0.176 alpha:0.42];
            break;
        case RoyalButtonStyleQuiet:
            _normalBg = [[UIColor clearColor] retain];
            _pressedBg = [[RoyalTheme borderGold] retain];
            titleColor = [RoyalTheme textSecondary];
            borderColor = [UIColor clearColor];
            bw = 0.0;
            break;
        case RoyalButtonStyleGlass:
        default:
            _normalBg = [[UIColor colorWithRed:0.996 green:0.988 blue:0.973 alpha:0.90] retain];
            _pressedBg = [[RoyalTheme bgChampagne] retain];
            titleColor = [RoyalTheme textPrimary];
            borderColor = [RoyalTheme borderGold];
            break;
    }

    self.backgroundColor = _normalBg;
    [self setTitleColor:titleColor forState:UIControlStateNormal];
    [self setTitleColor:[titleColor colorWithAlphaComponent:0.7] forState:UIControlStateHighlighted];
    self.layer.borderWidth = bw;
    self.layer.borderColor = borderColor.CGColor;
}

- (void)setIcon:(RoyalIconType)icon {
    UIColor *iconColor = [self titleColorForState:UIControlStateNormal];
    if (_royalStyle == RoyalButtonStyleGlass || _royalStyle == RoyalButtonStyleChampagne) {
        iconColor = [RoyalTheme accentGoldDeep];
    }
    UIImage *img = [RoyalIcon icon:icon size:16.0 color:iconColor];
    [self setImage:img forState:UIControlStateNormal];
    self.imageEdgeInsets = UIEdgeInsetsMake(0, -6, 0, 4);
    self.titleEdgeInsets = UIEdgeInsetsMake(0, 4, 0, 0);
}

- (void)royalTouchDown {
    [RoyalSoundFeedback playTap];
    NSTimeInterval d = [RoyalTheme duration:0.08];
    [UIView animateWithDuration:d animations:^{
        self.transform = CGAffineTransformMakeScale(0.982, 0.982);
        if (_pressedBg) self.backgroundColor = _pressedBg;
    }];
}

- (void)royalTouchUp {
    NSTimeInterval d = [RoyalTheme duration:0.16];
    [UIView animateWithDuration:d animations:^{
        self.transform = CGAffineTransformIdentity;
        if (_normalBg) self.backgroundColor = _normalBg;
    }];
}

@end

#pragma mark - RoyalStatusPill

@implementation RoyalStatusPill

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithRed:0.996 green:0.988 blue:0.973 alpha:0.90];
        self.layer.cornerRadius = frame.size.height * 0.5;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [RoyalTheme borderGold].CGColor;

        _dotView = [[UIView alloc] initWithFrame:CGRectMake(10, (frame.size.height - 8) * 0.5, 8, 8)];
        _dotView.layer.cornerRadius = 4.0;
        _dotView.backgroundColor = [RoyalTheme statusNeutral];
        [self addSubview:_dotView];

        _textLabel = [[UILabel alloc] initWithFrame:CGRectMake(23, 0, MAX(10, frame.size.width - 33), frame.size.height)];
        _textLabel.backgroundColor = [UIColor clearColor];
        _textLabel.font = [RoyalTheme fontUISemibold:11.5];
        _textLabel.textColor = [RoyalTheme textSecondary];
        _textLabel.adjustsFontSizeToFitWidth = YES;
        _textLabel.minimumScaleFactor = 0.75;
        [self addSubview:_textLabel];
    }
    return self;
}

- (void)dealloc {
    [_dotView release];
    [_textLabel release];
    [super dealloc];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.cornerRadius = self.bounds.size.height * 0.5;
    _dotView.frame = CGRectMake(10, (self.bounds.size.height - 8) * 0.5, 8, 8);
    _textLabel.frame = CGRectMake(23, 0, MAX(10, self.bounds.size.width - 33), self.bounds.size.height);
}

- (void)setStatusText:(NSString *)text color:(UIColor *)color online:(BOOL)online {
    _textLabel.text = text ? text : @"";
    _dotView.backgroundColor = color ? color : [RoyalTheme statusNeutral];
    _textLabel.textColor = online ? [RoyalTheme textPrimary] : [RoyalTheme textSecondary];
}

@end

#pragma mark - RoyalSoundFeedback

@implementation RoyalSoundFeedback

+ (BOOL)isEnabled {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:LINKRoyalSoundDefaultsKey] == nil) {
        return YES;
    }
    return [ud boolForKey:LINKRoyalSoundDefaultsKey];
}

+ (void)setEnabled:(BOOL)enabled {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setBool:enabled forKey:LINKRoyalSoundDefaultsKey];
    [ud synchronize];
}

+ (void)playTap {
    if (![self isEnabled]) return;
    AudioServicesPlaySystemSound(1104);
}

+ (void)playConfirm {
    if (![self isEnabled]) return;
    AudioServicesPlaySystemSound(1103);
}

+ (void)playChime {
    if (![self isEnabled]) return;
    AudioServicesPlaySystemSound(1005);
}

@end
