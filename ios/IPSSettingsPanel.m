#import "IPSSettingsPanel.h"
#import "IPSVideoToolboxProbe.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kPanelWidth = 332.0;
static const CGFloat kRowHeight = 40.0;
static const CGFloat kHandleVisibleWidth = 16.0;
static const CGFloat kHandleHeight = 62.0;
static const NSTimeInterval kSlideDuration = 0.22;

@interface IPSSettingsPanel () <UITextFieldDelegate, UIGestureRecognizerDelegate>
@end

@implementation IPSSettingsPanel {
    UIView *_dimmer;
    UIView *_sheet;
    UIScrollView *_scroll;
    UIView *_handle;
    UIView *_parentView; // weak
    UISwipeGestureRecognizer *_edgeSwipe;

    UILabel *_statusValue;
    UILabel *_fpsValue;
    UILabel *_decodeValue;
    UILabel *_mbpsValue;
    UILabel *_netFPSValue;
    UILabel *_droppedValue;
    UILabel *_sizeValue;
    UILabel *_codecValue;

    UITextField *_hostField;
    UISegmentedControl *_modeControl;
    UISegmentedControl *_displayModeControl;
    UISegmentedControl *_retinaProfileControl;
    UISegmentedControl *_stdProfileControl;
    UISegmentedControl *_scaleControl;
    UILabel *_scaleFeedbackLabel;
    UISwitch *_adaptiveSwitch;
    UISwitch *_overlayStatsSwitch;
    UILabel *_hostTelemetryLabel;
    UILabel *_hwProbeLabel;

    NSString *_host;
    BOOL _isOpen;
    BOOL _probedHW;
}

@synthesize delegate = _delegate;
@synthesize isOpen = _isOpen;

- (id)initWithHost:(NSString *)host {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _host = [host copy];
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = YES;
        self.userInteractionEnabled = YES;
    }
    return self;
}

- (void)dealloc {
    if (_edgeSwipe && _parentView) {
        [_parentView removeGestureRecognizer:_edgeSwipe];
    }
    _edgeSwipe.delegate = nil;
    [_edgeSwipe release];
    [_host release];
    [super dealloc];
}

static BOOL IPSIsIOS7OrLater(void) {
    return [[[UIDevice currentDevice] systemVersion] floatValue] >= 7.0f;
}

static void IPSShrinkToFit(UILabel *label) {
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.68f;
}

- (void)styleSegmentedControl:(UISegmentedControl *)seg tint:(UIColor *)tint {
    seg.segmentedControlStyle = UISegmentedControlStyleBar;
    seg.tintColor = tint;
    if (IPSIsIOS7OrLater()) {
        NSDictionary *normal = [NSDictionary dictionaryWithObject:[UIColor colorWithWhite:1.0 alpha:0.90]
                                                          forKey:UITextAttributeTextColor];
        NSDictionary *selected = [NSDictionary dictionaryWithObject:[UIColor whiteColor]
                                                            forKey:UITextAttributeTextColor];
        [seg setTitleTextAttributes:normal forState:UIControlStateNormal];
        [seg setTitleTextAttributes:selected forState:UIControlStateSelected];
    }
}

#pragma mark - Setup

- (void)presentInView:(UIView *)parent {
    _parentView = parent;
    self.frame = parent.bounds;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [parent addSubview:self];

    [self buildDimmer];
    [self buildSheet];
    [self buildHandleInParent:parent];
}

- (void)buildDimmer {
    _dimmer = [[UIView alloc] initWithFrame:self.bounds];
    _dimmer.backgroundColor = [UIColor colorWithWhite:0 alpha:0.42];
    _dimmer.alpha = 0;
    _dimmer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _dimmer.userInteractionEnabled = NO;
    [self addSubview:_dimmer];
    [_dimmer release];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)];
    [_dimmer addGestureRecognizer:tap];
    [tap release];
}

- (void)buildSheet {
    CGRect bounds = self.bounds;
    CGFloat screenScale = [[UIScreen mainScreen] scale];
    if (screenScale < 1.0) screenScale = 1.0;

    _sheet = [[UIView alloc] initWithFrame:CGRectMake(bounds.size.width, 0, kPanelWidth, bounds.size.height)];
    _sheet.backgroundColor = [UIColor colorWithRed:0.102 green:0.094 blue:0.086 alpha:0.97];
    _sheet.autoresizingMask = UIViewAutoresizingFlexibleHeight | UIViewAutoresizingFlexibleLeftMargin;

    UIView *edge = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 1.0 / screenScale, bounds.size.height)];
    edge.backgroundColor = [UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:0.55];
    edge.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    [_sheet addSubview:edge];
    [edge release];

    _scroll = [[UIScrollView alloc] initWithFrame:_sheet.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.alwaysBounceVertical = YES;
    [_sheet addSubview:_scroll];
    [_scroll release];

    UISwipeGestureRecognizer *closeSwipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(close)];
    closeSwipe.direction = UISwipeGestureRecognizerDirectionRight;
    closeSwipe.cancelsTouchesInView = NO;
    [_sheet addGestureRecognizer:closeSwipe];
    [closeSwipe release];

    [self addSubview:_sheet];
    [_sheet release];

    CGFloat y = 18.0;

    // 1. Back to Workspace (prominently at top of expanded tray)
    [self addLauncherButtonAtY:y];
    y += 54.0;

    // 2. Streaming Profile
    y = [self addTitle:@"Streaming Profile" atY:y];
    y = [self addProfileControlsAtY:y];

    // 3. Desktop Scaling (100% - 200%, default 125%)
    y += 4.0;
    y = [self addTitle:@"Desktop Scaling (2048×1536)" atY:y];
    y = [self addScaleControlsAtY:y];

    // 4. Stats Overlay
    y += 2.0;
    y = [self addOverlayStatsRowAtY:y];

    // 5. Display, Touch & Connection Settings
    y += 6.0;
    y = [self addTitle:@"Display & Input Settings" atY:y];
    y = [self addDisplayAndAdaptiveRowsAtY:y];
    y = [self addModeSelectorAtY:y];
    y = [self addStatusRowAtY:y];
    y = [self addMetricsRowAtY:y];

    y += 4.0;
    y = [self addTitle:@"Mac Host & Transport" atY:y];
    y = [self addHostFieldAtY:y];
    y += 6.0;
    [self addReconnectButtonAtY:y];
    y += 48.0;

    // 6. Disconnect or Stop Display
    [self addStopDisplayButtonAtY:y];
    y += 50.0;

    y = [self addFooterAtY:y];
    _scroll.contentSize = CGSizeMake(kPanelWidth, y + 14.0);
}

- (void)buildHandleInParent:(UIView *)parent {
    CGRect bounds = self.bounds;
    CGFloat screenScale = [[UIScreen mainScreen] scale];
    if (screenScale < 1.0) screenScale = 1.0;

    // Sleek 16x62pt translucent antique-gold handle flush against the right edge
    _handle = [[UIView alloc] initWithFrame:CGRectMake(bounds.size.width - kHandleVisibleWidth,
                                                       floor((bounds.size.height - kHandleHeight) * 0.5),
                                                       kHandleVisibleWidth + 8.0,
                                                       kHandleHeight)];
    _handle.backgroundColor = [UIColor colorWithRed:0.122 green:0.098 blue:0.082 alpha:0.50];
    _handle.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    _handle.layer.cornerRadius = 8.0;
    _handle.layer.borderWidth = 1.0;
    _handle.layer.borderColor = [UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:0.52].CGColor;
    _handle.layer.contentsScale = screenScale;

    for (int i = 0; i < 3; i++) {
        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(6.5, 22.0 + i * 7.5, 3.0, 3.0)];
        dot.backgroundColor = [UIColor colorWithRed:0.835 green:0.749 blue:0.627 alpha:0.86];
        dot.layer.cornerRadius = 1.5;
        dot.layer.contentsScale = screenScale;
        dot.userInteractionEnabled = NO;
        [_handle addSubview:dot];
        [dot release];
    }

    [self addSubview:_handle];
    [_handle release];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggle)];
    [_handle addGestureRecognizer:tap];
    [tap release];

    UISwipeGestureRecognizer *handleSwipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(open)];
    handleSwipe.direction = UISwipeGestureRecognizerDirectionLeft;
    [_handle addGestureRecognizer:handleSwipe];
    [handleSwipe release];

    // Right-bezel inward swipe without blocking normal desktop taps near the edge
    _edgeSwipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(open)];
    _edgeSwipe.direction = UISwipeGestureRecognizerDirectionLeft;
    _edgeSwipe.cancelsTouchesInView = NO;
    _edgeSwipe.delaysTouchesBegan = NO;
    _edgeSwipe.delaysTouchesEnded = NO;
    _edgeSwipe.delegate = self;
    [parent addGestureRecognizer:_edgeSwipe];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (gestureRecognizer == _edgeSwipe) {
        if (_isOpen) return NO;
        CGPoint p = [touch locationInView:self];
        // Narrow 28pt bezel trigger on right edge so normal touchscreen interaction stays unobstructed
        return (p.x >= self.bounds.size.width - 28.0);
    }
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    (void)gestureRecognizer;
    (void)otherGestureRecognizer;
    return YES;
}

- (CGFloat)addTitle:(NSString *)text atY:(CGFloat)y {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(20, y, kPanelWidth - 40, 14)];
    label.text = [text uppercaseString];
    label.font = [UIFont boldSystemFontOfSize:10.0];
    label.textColor = [UIColor colorWithRed:0.835 green:0.749 blue:0.627 alpha:0.78];
    label.backgroundColor = [UIColor clearColor];
    [_scroll addSubview:label];
    [label release];
    return y + 18.0;
}

- (void)addLauncherButtonAtY:(CGFloat)y {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = CGRectMake(20, y, kPanelWidth - 40, 42);
    button.backgroundColor = [UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:0.96];
    button.layer.cornerRadius = 11.0;
    button.layer.borderWidth = 1.0;
    button.layer.borderColor = [UIColor colorWithRed:0.835 green:0.749 blue:0.627 alpha:0.85].CGColor;
    button.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:14.5] ?: [UIFont boldSystemFontOfSize:14.5];
    [button setTitle:@"◀  Back to Workspace" forState:UIControlStateNormal];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [button addTarget:self action:@selector(launcherTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:button];
}

- (CGFloat)addProfileControlsAtY:(CGFloat)y {
    _retinaProfileControl = [[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"Retina Quality", @"Retina Perf", nil]];
    _retinaProfileControl.frame = CGRectMake(20, y, kPanelWidth - 40, 30);
    [self styleSegmentedControl:_retinaProfileControl tint:[UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:1.0]];
    _retinaProfileControl.selectedSegmentIndex = 0; // Permanent Retina Quality default
    [_retinaProfileControl addTarget:self action:@selector(retinaProfileChanged) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_retinaProfileControl];
    [_retinaProfileControl release];
    y += 35.0;

    _stdProfileControl = [[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"Perf", @"Ultra", @"Balanced", @"Batt", @"Orig", nil]];
    _stdProfileControl.frame = CGRectMake(20, y, kPanelWidth - 40, 28);
    [self styleSegmentedControl:_stdProfileControl tint:[UIColor colorWithRed:0.561 green:0.420 blue:0.204 alpha:1.0]];
    _stdProfileControl.selectedSegmentIndex = UISegmentedControlNoSegment;
    [_stdProfileControl addTarget:self action:@selector(stdProfileChanged) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_stdProfileControl];
    [_stdProfileControl release];
    return y + 35.0;
}

- (CGFloat)addScaleControlsAtY:(CGFloat)y {
    _scaleControl = [[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"100%", @"125%", @"150%", @"175%", @"200%", nil]];
    _scaleControl.frame = CGRectMake(20, y, kPanelWidth - 40, 29);
    [self styleSegmentedControl:_scaleControl tint:[UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:1.0]];
    _scaleControl.selectedSegmentIndex = 1; // Permanent 125% default
    [_scaleControl addTarget:self action:@selector(scaleChanged) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_scaleControl];
    [_scaleControl release];
    y += 32.0;

    _scaleFeedbackLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, y, kPanelWidth - 40, 15)];
    _scaleFeedbackLabel.text = @"Native 2048×1536 framebuffer · Default 125%";
    _scaleFeedbackLabel.font = [UIFont systemFontOfSize:10.5];
    _scaleFeedbackLabel.textColor = [UIColor colorWithRed:0.835 green:0.749 blue:0.627 alpha:0.72];
    _scaleFeedbackLabel.backgroundColor = [UIColor clearColor];
    IPSShrinkToFit(_scaleFeedbackLabel);
    [_scroll addSubview:_scaleFeedbackLabel];
    [_scaleFeedbackLabel release];
    return y + 20.0;
}

- (CGFloat)addOverlayStatsRowAtY:(CGFloat)y {
    UIView *statCard = [self cardAtY:y height:38];
    UILabel *slbl = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, 150, 38)];
    slbl.text = @"Stats Overlay";
    slbl.font = [UIFont systemFontOfSize:13.5];
    slbl.textColor = [UIColor whiteColor];
    slbl.backgroundColor = [UIColor clearColor];
    [statCard addSubview:slbl];
    [slbl release];

    _overlayStatsSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(kPanelWidth - 40 - 65, 4, 51, 31)];
    _overlayStatsSwitch.on = NO;
    [_overlayStatsSwitch addTarget:self action:@selector(overlayStatsChanged) forControlEvents:UIControlEventValueChanged];
    [statCard addSubview:_overlayStatsSwitch];
    [_overlayStatsSwitch release];
    return y + 43.0;
}

- (CGFloat)addDisplayAndAdaptiveRowsAtY:(CGFloat)y {
    _displayModeControl = [[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"Extend", @"Mirror", nil]];
    _displayModeControl.frame = CGRectMake(20, y, kPanelWidth - 40, 28);
    [self styleSegmentedControl:_displayModeControl tint:[UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:1.0]];
    _displayModeControl.selectedSegmentIndex = 0;
    [_displayModeControl addTarget:self action:@selector(displayModeChanged) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_displayModeControl];
    [_displayModeControl release];
    y += 34.0;

    UIView *card = [self cardAtY:y height:38];
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, 150, 38)];
    lbl.text = @"Adaptive Quality";
    lbl.font = [UIFont systemFontOfSize:13.5];
    lbl.textColor = [UIColor whiteColor];
    lbl.backgroundColor = [UIColor clearColor];
    [card addSubview:lbl];
    [lbl release];

    _adaptiveSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(kPanelWidth - 40 - 65, 4, 51, 31)];
    _adaptiveSwitch.on = YES;
    [_adaptiveSwitch addTarget:self action:@selector(adaptiveChanged) forControlEvents:UIControlEventValueChanged];
    [card addSubview:_adaptiveSwitch];
    [_adaptiveSwitch release];
    return y + 44.0;
}

- (CGFloat)addModeSelectorAtY:(CGFloat)y {
    _modeControl = [[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"Wi-Fi", @"USB", nil]];
    _modeControl.frame = CGRectMake(20, y, kPanelWidth - 40, 28);
    [self styleSegmentedControl:_modeControl tint:[UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:1.0]];
    _modeControl.selectedSegmentIndex = 1;
    [_modeControl addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_modeControl];
    [_modeControl release];
    return y + 34.0;
}

- (CGFloat)addStatusRowAtY:(CGFloat)y {
    UIView *card = [self cardAtY:y height:kRowHeight];
    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, 96, kRowHeight)];
    name.text = @"Status";
    IPSShrinkToFit(name);
    name.font = [UIFont systemFontOfSize:13.5];
    name.textColor = [UIColor whiteColor];
    name.backgroundColor = [UIColor clearColor];
    [card addSubview:name];
    [name release];

    _statusValue = [[UILabel alloc] initWithFrame:CGRectMake(112, 0, kPanelWidth - 40 - 124, kRowHeight)];
    _statusValue.text = @"Connecting…";
    _statusValue.font = [UIFont systemFontOfSize:13.5];
    _statusValue.textColor = [UIColor colorWithRed:0.30 green:0.78 blue:0.47 alpha:1.0];
    _statusValue.textAlignment = UITextAlignmentRight;
    _statusValue.backgroundColor = [UIColor clearColor];
    IPSShrinkToFit(_statusValue);
    [card addSubview:_statusValue];
    [_statusValue release];
    return y + kRowHeight + 6.0;
}

- (CGFloat)addMetricsRowAtY:(CGFloat)y {
    CGFloat w = (kPanelWidth - 40) / 3.0;
    UIView *top = [self cardAtY:y height:52];
    _fpsValue    = [self metricInCard:top x:0     width:w caption:@"draw fps"];
    _decodeValue = [self metricInCard:top x:w     width:w caption:@"ms decode"];
    _mbpsValue   = [self metricInCard:top x:w * 2 width:w caption:@"Mbps"];
    y += 58.0;

    UIView *bottom = [self cardAtY:y height:52];
    _netFPSValue  = [self metricInCard:bottom x:0     width:w caption:@"net fps"];
    _droppedValue = [self metricInCard:bottom x:w     width:w caption:@"dropped"];
    _sizeValue    = [self metricInCard:bottom x:w * 2 width:w caption:@"resolution"];
    y += 58.0;

    UIView *codecRow = [self cardAtY:y height:32];
    UILabel *cl = [[UILabel alloc] initWithFrame:CGRectMake(12, 0, 64, 32)];
    cl.text = @"Codec";
    cl.font = [UIFont systemFontOfSize:12];
    cl.textColor = [UIColor colorWithWhite:1.0 alpha:0.62];
    cl.backgroundColor = [UIColor clearColor];
    [codecRow addSubview:cl];
    [cl release];

    _codecValue = [[UILabel alloc] initWithFrame:CGRectMake(76, 0, kPanelWidth - 40 - 88, 32)];
    _codecValue.text = @"Auto";
    _codecValue.font = [UIFont fontWithName:@"Menlo-Regular" size:11.0] ?: [UIFont systemFontOfSize:11.0];
    _codecValue.textColor = [UIColor colorWithRed:0.835 green:0.749 blue:0.627 alpha:1.0];
    _codecValue.textAlignment = UITextAlignmentRight;
    _codecValue.backgroundColor = [UIColor clearColor];
    IPSShrinkToFit(_codecValue);
    [codecRow addSubview:_codecValue];
    [_codecValue release];
    y += 38.0;

    _hostTelemetryLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, y, kPanelWidth - 40, 15)];
    _hostTelemetryLabel.text = @"Host telemetry: waiting…";
    _hostTelemetryLabel.font = [UIFont systemFontOfSize:10.5];
    _hostTelemetryLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    _hostTelemetryLabel.backgroundColor = [UIColor clearColor];
    IPSShrinkToFit(_hostTelemetryLabel);
    [_scroll addSubview:_hostTelemetryLabel];
    [_hostTelemetryLabel release];
    return y + 20.0;
}

- (UILabel *)metricInCard:(UIView *)card x:(CGFloat)x width:(CGFloat)w caption:(NSString *)caption {
    UILabel *value = [[UILabel alloc] initWithFrame:CGRectMake(x, 7, w, 22)];
    value.text = @"—";
    value.font = [UIFont fontWithName:@"Menlo-Bold" size:15.5] ?: [UIFont systemFontOfSize:16];
    value.textColor = [UIColor whiteColor];
    value.textAlignment = UITextAlignmentCenter;
    value.backgroundColor = [UIColor clearColor];
    IPSShrinkToFit(value);
    [card addSubview:value];

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(x, 31, w, 13)];
    label.text = caption;
    IPSShrinkToFit(label);
    label.font = [UIFont systemFontOfSize:10];
    label.textColor = [UIColor colorWithWhite:1.0 alpha:0.50];
    label.textAlignment = UITextAlignmentCenter;
    label.backgroundColor = [UIColor clearColor];
    [card addSubview:label];
    [label release];
    return [value autorelease];
}

- (CGFloat)addHostFieldAtY:(CGFloat)y {
    UIView *card = [self cardAtY:y height:kRowHeight];
    UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, 78, kRowHeight)];
    name.text = @"Address";
    IPSShrinkToFit(name);
    name.font = [UIFont systemFontOfSize:13.5];
    name.textColor = [UIColor whiteColor];
    name.backgroundColor = [UIColor clearColor];
    [card addSubview:name];
    [name release];

    _hostField = [[UITextField alloc] initWithFrame:CGRectMake(94, 0, kPanelWidth - 40 - 106, kRowHeight)];
    _hostField.text = _host;
    _hostField.placeholder = @"Automatic";
    _hostField.font = [UIFont systemFontOfSize:13.5];
    _hostField.textColor = [UIColor colorWithWhite:1.0 alpha:0.78];
    _hostField.textAlignment = UITextAlignmentRight;
    _hostField.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    _hostField.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    _hostField.keyboardAppearance = UIKeyboardAppearanceAlert;
    _hostField.autocorrectionType = UITextAutocorrectionTypeNo;
    _hostField.returnKeyType = UIReturnKeyDone;
    _hostField.delegate = self;
    [card addSubview:_hostField];
    [_hostField release];
    return y + kRowHeight + 6.0;
}

- (void)addReconnectButtonAtY:(CGFloat)y {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = CGRectMake(20, y, kPanelWidth - 40, 38);
    button.backgroundColor = [UIColor colorWithRed:0.561 green:0.420 blue:0.204 alpha:0.90];
    button.layer.cornerRadius = 10.0;
    button.layer.borderWidth = 1.0;
    button.layer.borderColor = [UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:0.45].CGColor;
    button.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [button setTitle:@"Reconnect Display" forState:UIControlStateNormal];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [button addTarget:self action:@selector(reconnectTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:button];
}

- (void)addStopDisplayButtonAtY:(CGFloat)y {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = CGRectMake(20, y, kPanelWidth - 40, 40);
    button.backgroundColor = [UIColor colorWithRed:0.68 green:0.20 blue:0.18 alpha:0.90];
    button.layer.cornerRadius = 10.0;
    button.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    [button setTitle:@"Disconnect & Stop Display" forState:UIControlStateNormal];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [button addTarget:self action:@selector(stopDisplayTapped) forControlEvents:UIControlEventTouchUpInside];
    [_scroll addSubview:button];
}

- (CGFloat)addFooterAtY:(CGFloat)y {
    _hwProbeLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, y, kPanelWidth - 40, 26)];
    _hwProbeLabel.text = @"Decoder: JPEG/Zlib NEON + OpenGL ES";
    _hwProbeLabel.numberOfLines = 2;
    _hwProbeLabel.font = [UIFont systemFontOfSize:10.0];
    _hwProbeLabel.textColor = [UIColor colorWithRed:0.835 green:0.749 blue:0.627 alpha:0.65];
    _hwProbeLabel.textAlignment = UITextAlignmentCenter;
    _hwProbeLabel.backgroundColor = [UIColor clearColor];
    IPSShrinkToFit(_hwProbeLabel);
    [_scroll addSubview:_hwProbeLabel];
    [_hwProbeLabel release];
    y += 28.0;

    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *version = [info objectForKey:@"CFBundleShortVersionString"];
    if (version.length == 0) version = @"?";
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(20, y, kPanelWidth - 40, 18)];
    label.text = [NSString stringWithFormat:@"LINK by Shuraim · %@", version];
    label.font = [UIFont systemFontOfSize:11.0];
    label.textColor = [UIColor colorWithRed:0.835 green:0.749 blue:0.627 alpha:0.48];
    label.textAlignment = UITextAlignmentCenter;
    label.backgroundColor = [UIColor clearColor];
    [_scroll addSubview:label];
    [label release];
    return y + 22.0;
}

- (UIView *)cardAtY:(CGFloat)y height:(CGFloat)height {
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(20, y, kPanelWidth - 40, height)];
    card.backgroundColor = [UIColor colorWithRed:0.961 green:0.937 blue:0.898 alpha:0.08];
    card.layer.cornerRadius = 10.0;
    card.layer.borderWidth = 1.0;
    card.layer.borderColor = [UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:0.22].CGColor;
    [_scroll addSubview:card];
    return [card autorelease];
}

#pragma mark - Actions & Open/Close

- (void)open {
    if (_isOpen) return;
    _isOpen = YES;
    _dimmer.userInteractionEnabled = YES;

    if (!_probedHW) {
        _probedHW = YES;
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
            NSString *probe = [IPSVideoToolboxProbe probeHardwareH264Capabilities];
            dispatch_async(dispatch_get_main_queue(), ^{
                _hwProbeLabel.text = probe;
            });
        });
    }

    [UIView animateWithDuration:kSlideDuration delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        CGRect f = _sheet.frame;
        f.origin.x = self.bounds.size.width - kPanelWidth;
        _sheet.frame = f;
        _dimmer.alpha = 1.0;
        _handle.alpha = 0.0;
    } completion:NULL];
}

- (void)close {
    if (!_isOpen) return;
    _isOpen = NO;
    [_hostField resignFirstResponder];
    _dimmer.userInteractionEnabled = NO;
    [UIView animateWithDuration:kSlideDuration delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        CGRect f = _sheet.frame;
        f.origin.x = self.bounds.size.width;
        _sheet.frame = f;
        _dimmer.alpha = 0.0;
        _handle.alpha = 1.0;
    } completion:NULL];
}

- (void)toggle { if (_isOpen) [self close]; else [self open]; }

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (!_isOpen) {
        return (hit == _handle) ? hit : nil;
    }
    return hit;
}

- (void)modeChanged {
    BOOL usb = (_modeControl.selectedSegmentIndex == 1);
    if ([_delegate respondsToSelector:@selector(settingsPanelDidSelectUSB:)]) [_delegate settingsPanelDidSelectUSB:usb];
}

- (void)setUSBSelected:(BOOL)usb { _modeControl.selectedSegmentIndex = usb ? 1 : 0; }

- (void)displayModeChanged {
    NSString *mode = (_displayModeControl.selectedSegmentIndex == 1) ? @"mirror" : @"extend";
    if ([_delegate respondsToSelector:@selector(settingsPanelDidSelectDisplayMode:)]) [_delegate settingsPanelDidSelectDisplayMode:mode];
}

- (void)setDisplayModeSelected:(NSString *)displayMode {
    _displayModeControl.selectedSegmentIndex = [displayMode isEqualToString:@"mirror"] ? 1 : 0;
}

- (void)retinaProfileChanged {
    NSInteger idx = _retinaProfileControl.selectedSegmentIndex;
    if (idx == UISegmentedControlNoSegment) return;
    _stdProfileControl.selectedSegmentIndex = UISegmentedControlNoSegment;
    NSString *prof = (idx == 0) ? @"retina" : @"retina-performance";
    if ([_delegate respondsToSelector:@selector(settingsPanelDidSelectProfile:)]) [_delegate settingsPanelDidSelectProfile:prof];
}

- (void)stdProfileChanged {
    NSInteger idx = _stdProfileControl.selectedSegmentIndex;
    if (idx == UISegmentedControlNoSegment) return;
    _retinaProfileControl.selectedSegmentIndex = UISegmentedControlNoSegment;
    NSArray *names = [NSArray arrayWithObjects:@"performance", @"ultra", @"balanced", @"battery", @"original", nil];
    if (idx >= 0 && idx < (NSInteger)names.count && [_delegate respondsToSelector:@selector(settingsPanelDidSelectProfile:)]) {
        [_delegate settingsPanelDidSelectProfile:[names objectAtIndex:(NSUInteger)idx]];
    }
}

- (void)setProfileSelected:(NSString *)profile {
    if ([profile isEqualToString:@"retina"]) {
        _retinaProfileControl.selectedSegmentIndex = 0;
        _stdProfileControl.selectedSegmentIndex = UISegmentedControlNoSegment;
    } else if ([profile isEqualToString:@"retina-performance"]) {
        _retinaProfileControl.selectedSegmentIndex = 1;
        _stdProfileControl.selectedSegmentIndex = UISegmentedControlNoSegment;
    } else {
        _retinaProfileControl.selectedSegmentIndex = UISegmentedControlNoSegment;
        NSArray *names = [NSArray arrayWithObjects:@"performance", @"ultra", @"balanced", @"battery", @"original", nil];
        NSUInteger idx = [names indexOfObject:profile];
        if (idx != NSNotFound) _stdProfileControl.selectedSegmentIndex = (NSInteger)idx;
    }
}

- (void)scaleChanged {
    const double vals[5] = {1.0, 1.25, 1.5, 1.75, 2.0};
    NSInteger idx = _scaleControl.selectedSegmentIndex;
    if (idx >= 0 && idx < 5 && [_delegate respondsToSelector:@selector(settingsPanelDidSelectScale:)]) {
        double sc = vals[idx];
        [self setScaleFeedback:[NSString stringWithFormat:@"Applying %d%% scaling (2048×1536 native)…", (int)(sc * 100.0 + 0.5)] isError:NO];
        [_delegate settingsPanelDidSelectScale:sc];
    }
}

- (void)setScaleSelected:(double)scale {
    if (scale < 1.12) _scaleControl.selectedSegmentIndex = 0;
    else if (scale < 1.38) _scaleControl.selectedSegmentIndex = 1;
    else if (scale < 1.63) _scaleControl.selectedSegmentIndex = 2;
    else if (scale < 1.88) _scaleControl.selectedSegmentIndex = 3;
    else _scaleControl.selectedSegmentIndex = 4;
    [self setScaleFeedback:[NSString stringWithFormat:@"Native 2048×1536 · Scale %d%%", (int)(scale * 100.0 + 0.5)] isError:NO];
}

- (void)setScaleFeedback:(NSString *)message isError:(BOOL)isError {
    _scaleFeedbackLabel.text = message ?: @"";
    _scaleFeedbackLabel.textColor = isError
        ? [UIColor colorWithRed:0.95 green:0.45 blue:0.42 alpha:0.95]
        : [UIColor colorWithRed:0.835 green:0.749 blue:0.627 alpha:0.72];
}

- (void)adaptiveChanged {
    if ([_delegate respondsToSelector:@selector(settingsPanelDidToggleAdaptive:)]) [_delegate settingsPanelDidToggleAdaptive:_adaptiveSwitch.on];
}

- (void)overlayStatsChanged {
    if ([_delegate respondsToSelector:@selector(settingsPanelDidToggleOverlayStats:)]) [_delegate settingsPanelDidToggleOverlayStats:_overlayStatsSwitch.on];
}

- (void)reconnectTapped {
    NSString *entered = [_hostField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSString *current = _host ? _host : @"";
    if (![entered isEqualToString:current]) {
        [_host release];
        _host = (entered.length > 0) ? [entered copy] : nil;
        if ([_delegate respondsToSelector:@selector(settingsPanelDidChangeHost:)]) [_delegate settingsPanelDidChangeHost:entered];
    }
    if ([_delegate respondsToSelector:@selector(settingsPanelDidRequestReconnect)]) [_delegate settingsPanelDidRequestReconnect];
    [self close];
}

- (void)launcherTapped {
    [self close];
    if ([_delegate respondsToSelector:@selector(settingsPanelDidRequestLauncher)]) [_delegate settingsPanelDidRequestLauncher];
}

- (void)stopDisplayTapped {
    [self close];
    if ([_delegate respondsToSelector:@selector(settingsPanelDidRequestStopDisplay)]) [_delegate settingsPanelDidRequestStopDisplay];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField { [textField resignFirstResponder]; return YES; }

- (void)setDiscoveredHost:(NSString *)host name:(NSString *)name {
    (void)name;
    _hostField.placeholder = [NSString stringWithFormat:@"Auto · %@", host];
}

- (void)updateConnection:(NSString *)kind
                 drawFPS:(double)drawFPS
                  netFPS:(double)netFPS
                decodeMS:(double)decodeMS
                    mbps:(double)mbps
                 dropped:(NSUInteger)dropped
               frameSize:(CGSize)frameSize
                   codec:(NSString *)codec {
    _statusValue.text = kind;
    _fpsValue.text = [NSString stringWithFormat:@"%.0f", drawFPS];
    _decodeValue.text = [NSString stringWithFormat:@"%.0f", decodeMS];
    _mbpsValue.text = [NSString stringWithFormat:@"%.1f", mbps];
    _netFPSValue.text = [NSString stringWithFormat:@"%.0f", netFPS];
    _droppedValue.text = [NSString stringWithFormat:@"%lu", (unsigned long)dropped];
    _sizeValue.text = (frameSize.width > 0)
        ? [NSString stringWithFormat:@"%.0f×%.0f", frameSize.width, frameSize.height]
        : @"—";
    if (codec.length > 0) _codecValue.text = codec;
}

- (void)updateHostTelemetry:(NSString *)telemetry {
    _hostTelemetryLabel.text = telemetry ?: @"";
}

@end
