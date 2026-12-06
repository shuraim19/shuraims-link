#import "IPSInputVC.h"
#import "IPSHubClient.h"
#import "RoyalTheme.h"
#import "RoyalIcon.h"
#import <QuartzCore/QuartzCore.h>

@interface IPSTrackpadSurface : UIView
@property (nonatomic, assign) CGFloat sensitivity;
@property (nonatomic, copy) void (^onMove)(CGFloat dx, CGFloat dy);
@property (nonatomic, copy) void (^onScroll)(CGFloat dx, CGFloat dy);
@property (nonatomic, copy) void (^onClick)(NSString *button);
@end

@implementation IPSTrackpadSurface {
    CGPoint _lastPt;
    NSUInteger _touchCount;
    BOOL _moved;
    CFAbsoluteTime _downTime;
}
@synthesize sensitivity = _sensitivity, onMove = _onMove, onScroll = _onScroll, onClick = _onClick;

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _sensitivity = 1.0;
        self.multipleTouchEnabled = YES;
        self.backgroundColor = [UIColor colorWithRed:0.957 green:0.933 blue:0.886 alpha:0.94];
        self.layer.cornerRadius = 18.0;
        self.layer.borderWidth = 1.4;
        self.layer.borderColor = [RoyalTheme borderGoldStrong].CGColor;
    }
    return self;
}

- (void)dealloc {
    [_onMove release];
    [_onScroll release];
    [_onClick release];
    [super dealloc];
}

// Keep touch surface completely responsive: no animations or gesture recognizers intercepting touches
- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    NSSet *all = [event allTouches];
    _touchCount = all.count;
    _moved = NO;
    _downTime = CFAbsoluteTimeGetCurrent();
    UITouch *t = [touches anyObject];
    _lastPt = [t locationInView:self];
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    NSSet *all = [event allTouches];
    UITouch *t = [touches anyObject];
    CGPoint p = [t locationInView:self];
    CGFloat dx = p.x - _lastPt.x;
    CGFloat dy = p.y - _lastPt.y;
    _lastPt = p;
    if (fabs(dx) + fabs(dy) > 1.0) _moved = YES;

    if (all.count >= 2) {
        if (_onScroll) _onScroll(-dx * 1.2, -dy * 1.2);
    } else {
        if (_onMove) _onMove(dx * _sensitivity, dy * _sensitivity);
    }
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    (void)touches; (void)event;
    if (!_moved && (CFAbsoluteTimeGetCurrent() - _downTime) < 0.25) {
        if (_touchCount >= 2) {
            if (_onClick) _onClick(@"right");
        } else {
            if (_onClick) _onClick(@"left");
        }
    }
}
@end

@interface IPSInputVC () <UITextFieldDelegate>
@end

@implementation IPSInputVC {
    RoyalGlassView *_topCard;
    IPSTrackpadSurface *_pad;
    UILabel *_padTitle;
    UILabel *_padHint;
    UISlider *_sensSlider;
    UILabel *_sensLabel;
    RoyalButton *_leftBtn;
    RoyalButton *_midBtn;
    RoyalButton *_rightBtn;
    UITextField *_kbdField;
    UIView *_shortcutsBar;
    UIView *_mediaBar;
    CFAbsoluteTime _lastSend;
    CGFloat _accumDX;
    CGFloat _accumDY;
}

- (void)dealloc {
    [_topCard release];
    [_pad release];
    [_padTitle release];
    [_padHint release];
    [_sensSlider release];
    [_sensLabel release];
    [_leftBtn release];
    [_midBtn release];
    [_rightBtn release];
    [_kbdField release];
    [_shortcutsBar release];
    [_mediaBar release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Trackpad";
    self.view.backgroundColor = [UIColor clearColor];

    _topCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStylePanel];
    [self.view addSubview:_topCard];

    _kbdField = [[RoyalTheme textFieldWithFrame:CGRectZero placeholder:@"Tap here to type directly to Ubuntu Wayland…"] retain];
    _kbdField.delegate = self;
    _kbdField.returnKeyType = UIReturnKeySend;
    [_topCard addSubview:_kbdField];

    _shortcutsBar = [[UIView alloc] initWithFrame:CGRectZero];
    [_topCard addSubview:_shortcutsBar];
    [self populateShortcuts];

    _mediaBar = [[UIView alloc] initWithFrame:CGRectZero];
    [_topCard addSubview:_mediaBar];
    [self populateMedia];

    _sensLabel = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontMonoBold:12] color:[RoyalTheme accentGoldDeep]] retain];
    _sensLabel.text = @"SENSITIVITY 1.0x (1:1 GNOME)";
    [_topCard addSubview:_sensLabel];

    _sensSlider = [[UISlider alloc] initWithFrame:CGRectZero];
    _sensSlider.minimumValue = 0.5;
    _sensSlider.maximumValue = 3.0;
    _sensSlider.value = 1.0;
    if ([_sensSlider respondsToSelector:@selector(setMinimumTrackTintColor:)]) {
        _sensSlider.minimumTrackTintColor = [RoyalTheme accentGold];
        _sensSlider.maximumTrackTintColor = [RoyalTheme bgChampagne];
    }
    [_sensSlider addTarget:self action:@selector(sensChanged) forControlEvents:UIControlEventValueChanged];
    [_topCard addSubview:_sensSlider];

    _pad = [[IPSTrackpadSurface alloc] initWithFrame:CGRectZero];
    _pad.onMove = ^(CGFloat dx, CGFloat dy) { [self queueMoveDX:dx dy:dy]; };
    _pad.onScroll = ^(CGFloat dx, CGFloat dy) { [self sendScrollDX:dx dy:dy]; };
    _pad.onClick = ^(NSString *btn) { [self sendClick:btn]; };
    [self.view addSubview:_pad];

    _padTitle = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontSerifTitle:18] color:[RoyalTheme textTertiary]] retain];
    _padTitle.text = @"PRECISION CHAMPAGNE TRACKPAD";
    _padTitle.textAlignment = UITextAlignmentCenter;
    _padTitle.userInteractionEnabled = NO;
    [_pad addSubview:_padTitle];

    _padHint = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontUIRegular:12.5] color:[RoyalTheme textSecondary]] retain];
    _padHint.text = @"1-Finger Move / Tap = Left Click · 2-Finger Drag = Scroll / Tap = Right Click";
    _padHint.textAlignment = UITextAlignmentCenter;
    _padHint.adjustsFontSizeToFitWidth = YES;
    _padHint.minimumScaleFactor = 0.7;
    _padHint.userInteractionEnabled = NO;
    [_pad addSubview:_padHint];

    _leftBtn = [[RoyalButton buttonWithTitle:@"Left Click" style:RoyalButtonStyleGlass frame:CGRectZero] retain];
    [_leftBtn addTarget:self action:@selector(leftTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_leftBtn];

    _midBtn = [[RoyalButton buttonWithTitle:@"Middle" style:RoyalButtonStyleChampagne frame:CGRectZero] retain];
    [_midBtn addTarget:self action:@selector(midTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_midBtn];

    _rightBtn = [[RoyalButton buttonWithTitle:@"Right Click" style:RoyalButtonStyleGlass frame:CGRectZero] retain];
    [_rightBtn addTarget:self action:@selector(rightTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_rightBtn];
}

- (void)populateShortcuts {
    NSArray *items = [NSArray arrayWithObjects:
        @"Esc", @"Tab", @"Super", @"Ctrl+C", @"Ctrl+V", @"Ctrl+Z", @"Alt+Tab", @"Ctrl+Alt+T", @"Up", @"Down", @"Left", @"Right", nil];
    for (NSUInteger i = 0; i < items.count; i++) {
        RoyalButton *b = [RoyalButton buttonWithTitle:[items objectAtIndex:i] style:RoyalButtonStyleGlass frame:CGRectZero];
        b.titleLabel.font = [RoyalTheme fontMonoBold:11];
        b.tag = (NSInteger)i;
        [b addTarget:self action:@selector(shortcutTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_shortcutsBar addSubview:b];
    }
}

- (void)populateMedia {
    NSArray *items = [NSArray arrayWithObjects:@"Prev", @"Play/Pause", @"Next", @"Vol -", @"Vol +", @"Mute", nil];
    for (NSUInteger i = 0; i < items.count; i++) {
        RoyalButtonStyle st = (i == 1) ? RoyalButtonStylePrimaryGold : RoyalButtonStyleChampagne;
        RoyalButton *b = [RoyalButton buttonWithTitle:[items objectAtIndex:i] style:st frame:CGRectZero];
        b.titleLabel.font = [RoyalTheme fontUISemibold:11.5];
        b.tag = (NSInteger)i;
        [b addTarget:self action:@selector(mediaTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_mediaBar addSubview:b];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    if (b.size.width <= 0) return;

    CGFloat pad = 18.0;
    CGFloat w = b.size.width - pad * 2.0;
    CGFloat topCardH = 204.0;
    _topCard.frame = CGRectMake(pad, 14.0, w, topCardH);

    CGFloat inW = w - 24.0;
    _kbdField.frame = CGRectMake(12, 12, inW, 38);
    _shortcutsBar.frame = CGRectMake(12, 58, inW, 68);
    [self layoutRowButtons:_shortcutsBar rows:2 cols:6];

    _mediaBar.frame = CGRectMake(12, 132, inW, 34);
    [self layoutRowButtons:_mediaBar rows:1 cols:6];

    _sensLabel.frame = CGRectMake(12, 172, 188, 26);
    _sensSlider.frame = CGRectMake(204, 170, inW - 192, 28);

    // Trackpad dock is auto-hidden, so buttons rest cleanly near bottom
    CGFloat btnH = 48.0;
    CGFloat btnY = b.size.height - btnH - 14.0;
    CGFloat bw3 = (w - 16.0) / 3.0;
    _leftBtn.frame = CGRectMake(pad, btnY, bw3, btnH);
    _midBtn.frame = CGRectMake(pad + bw3 + 8.0, btnY, bw3, btnH);
    _rightBtn.frame = CGRectMake(pad + (bw3 + 8.0) * 2.0, btnY, bw3, btnH);

    CGFloat padY = 14.0 + topCardH + 12.0;
    CGFloat padH = MAX(140.0, btnY - padY - 12.0);
    _pad.frame = CGRectMake(pad, padY, w, padH);
    _padTitle.frame = CGRectMake(16, floor(padH * 0.5) - 18, w - 32, 24);
    _padHint.frame = CGRectMake(16, padH - 30, w - 32, 20);
}

- (void)layoutRowButtons:(UIView *)container rows:(NSInteger)rows cols:(NSInteger)cols {
    NSArray *subs = container.subviews;
    CGFloat w = container.bounds.size.width;
    CGFloat h = container.bounds.size.height;
    CGFloat gap = 6.0;
    CGFloat bw = (w - gap * (cols - 1)) / cols;
    CGFloat bh = (h - gap * (rows - 1)) / rows;
    for (NSUInteger i = 0; i < subs.count; i++) {
        UIView *v = [subs objectAtIndex:i];
        NSInteger r = (NSInteger)(i / cols);
        NSInteger c = (NSInteger)(i % cols);
        v.frame = CGRectMake(c * (bw + gap), r * (bh + gap), bw, bh);
    }
}

- (void)sensChanged {
    _pad.sensitivity = _sensSlider.value;
    if (fabs(_sensSlider.value - 1.0) < 0.05) {
        _pad.sensitivity = 1.0;
        _sensLabel.text = @"SENSITIVITY 1.0x (1:1 GNOME)";
    } else {
        _sensLabel.text = [NSString stringWithFormat:@"SENSITIVITY %.1fx", _sensSlider.value];
    }
}

- (void)queueMoveDX:(CGFloat)dx dy:(CGFloat)dy {
    _accumDX += dx;
    _accumDY += dy;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - _lastSend < 0.016) return;
    _lastSend = now;
    CGFloat sendX = _accumDX, sendY = _accumDY;
    _accumDX = 0; _accumDY = 0;
    if (fabs(sendX) < 0.05 && fabs(sendY) < 0.05) return;
    NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:
        @"move", @"kind",
        [NSNumber numberWithDouble:sendX], @"dx",
        [NSNumber numberWithDouble:sendY], @"dy",
        nil];
    [[IPSHubClient shared] post:@"/api/v1/input" json:body completion:nil];
}

- (void)sendScrollDX:(CGFloat)dx dy:(CGFloat)dy {
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - _lastSend < 0.04) return;
    _lastSend = now;
    NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:
        @"scroll", @"kind",
        [NSNumber numberWithDouble:dx], @"dx",
        [NSNumber numberWithDouble:dy], @"dy",
        nil];
    [[IPSHubClient shared] post:@"/api/v1/input" json:body completion:nil];
}

- (void)sendClick:(NSString *)btn {
    NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:
        @"click", @"kind", btn, @"button", @"click", @"action", nil];
    [[IPSHubClient shared] post:@"/api/v1/input" json:body completion:nil];
}

- (void)leftTapped  { [self sendClick:@"left"]; }
- (void)midTapped   { [self sendClick:@"middle"]; }
- (void)rightTapped { [self sendClick:@"right"]; }

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    (void)textField;
    if (string.length == 0 && range.length > 0) {
        NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:@"key", @"kind", @"backspace", @"key", nil];
        [[IPSHubClient shared] post:@"/api/v1/input" json:body completion:nil];
        return YES;
    }
    if (string.length > 0) {
        NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:@"text", @"kind", string, @"text", nil];
        [[IPSHubClient shared] post:@"/api/v1/input" json:body completion:nil];
    }
    return YES;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:@"key", @"kind", @"return", @"key", nil];
    [[IPSHubClient shared] post:@"/api/v1/input" json:body completion:nil];
    textField.text = @"";
    return NO;
}

- (void)shortcutTapped:(UIButton *)sender {
    NSString *title = [sender titleForState:UIControlStateNormal];
    NSArray *keys = nil;
    if ([title isEqualToString:@"Ctrl+C"]) keys = [NSArray arrayWithObjects:@"ctrl", @"c", nil];
    else if ([title isEqualToString:@"Ctrl+V"]) keys = [NSArray arrayWithObjects:@"ctrl", @"v", nil];
    else if ([title isEqualToString:@"Ctrl+Z"]) keys = [NSArray arrayWithObjects:@"ctrl", @"z", nil];
    else if ([title isEqualToString:@"Alt+Tab"]) keys = [NSArray arrayWithObjects:@"alt", @"tab", nil];
    else if ([title isEqualToString:@"Ctrl+Alt+T"]) keys = [NSArray arrayWithObjects:@"ctrl", @"alt", @"t", nil];
    else keys = [NSArray arrayWithObject:[title lowercaseString]];

    NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:@"combo", @"kind", keys, @"keys", nil];
    [[IPSHubClient shared] post:@"/api/v1/input" json:body completion:nil];
}

- (void)mediaTapped:(UIButton *)sender {
    NSInteger idx = sender.tag;
    if (idx <= 2) {
        NSString *cmd = (idx == 0) ? @"Previous" : ((idx == 1) ? @"PlayPause" : @"Next");
        NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:
            @"media_cmd", @"action",
            [NSDictionary dictionaryWithObject:cmd forKey:@"cmd"], @"args",
            nil];
        [[IPSHubClient shared] post:@"/api/v1/deck/exec" json:body completion:nil];
    } else if (idx == 3 || idx == 4) {
        NSInteger delta = (idx == 3) ? -5 : 5;
        NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:
            @"volume_delta", @"action",
            [NSDictionary dictionaryWithObject:[NSNumber numberWithInteger:delta] forKey:@"delta"], @"args",
            nil];
        [[IPSHubClient shared] post:@"/api/v1/deck/exec" json:body completion:nil];
    } else {
        [[IPSHubClient shared] post:@"/api/v1/deck/exec" json:[NSDictionary dictionaryWithObject:@"volume_mute" forKey:@"action"] completion:nil];
    }
}

@end
