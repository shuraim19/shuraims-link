#import "IPSCalculatorVC.h"
#import "RoyalTheme.h"

@implementation IPSCalculatorVC {
    RoyalGlassView *_displayCard;
    UILabel *_opBadgeLbl;
    UILabel *_displayLbl;
    RoyalGlassView *_basesCard;
    UILabel *_basesLbl;
    UIView *_keypad;
    long long _acc;
    long long _cur;
    NSString *_op;
    BOOL _clearNext;
}

- (void)dealloc {
    [_displayCard release];
    [_opBadgeLbl release];
    [_displayLbl release];
    [_basesCard release];
    [_basesLbl release];
    [_keypad release];
    [_op release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Calculator";
    self.view.backgroundColor = [UIColor clearColor];

    // Deep Espresso calculation readout
    _displayCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleEspresso];
    _displayCard.cornerRadius = 18.0;
    [self.view addSubview:_displayCard];

    UILabel *eb = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(20, 12, 240, 12) text:@"OFFLINE IPAD CPU · 64-BIT PROGRAMMER"];
    eb.textColor = [RoyalTheme accentChampagne];
    eb.tag = 101;
    [_displayCard addSubview:eb];

    _opBadgeLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontMonoBold:14] color:[RoyalTheme accentGold]] retain];
    _opBadgeLbl.textAlignment = UITextAlignmentRight;
    [_displayCard addSubview:_opBadgeLbl];

    _displayLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontMonoBold:44] color:[RoyalTheme textOnDark]] retain];
    _displayLbl.textAlignment = UITextAlignmentRight;
    _displayLbl.adjustsFontSizeToFitWidth = YES;
    _displayLbl.minimumScaleFactor = 0.45;
    [_displayCard addSubview:_displayLbl];

    // Frosted base inspector bar
    _basesCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStylePanel];
    _basesCard.cornerRadius = 12.0;
    [self.view addSubview:_basesCard];

    _basesLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontMonoBold:13] color:[RoyalTheme accentGoldDeep]] retain];
    _basesLbl.textAlignment = UITextAlignmentCenter;
    _basesLbl.adjustsFontSizeToFitWidth = YES;
    _basesLbl.minimumScaleFactor = 0.65;
    [_basesCard addSubview:_basesLbl];

    _keypad = [[UIView alloc] initWithFrame:CGRectZero];
    [self.view addSubview:_keypad];

    NSArray *keys = [NSArray arrayWithObjects:
        @"7", @"8", @"9", @"/", @"AND",
        @"4", @"5", @"6", @"*", @"OR",
        @"1", @"2", @"3", @"-", @"XOR",
        @"C", @"0", @"DEL", @"+", @"<<1",
        @"±", @"MOD", @"NOT", @">>1", @"=",
        nil];

    for (NSUInteger i = 0; i < keys.count; i++) {
        NSString *t = [keys objectAtIndex:i];
        BOOL isPrimaryOp = ([t isEqualToString:@"/"] || [t isEqualToString:@"*"] || [t isEqualToString:@"-"] ||
                            [t isEqualToString:@"+"] || [t isEqualToString:@"="]);
        BOOL isBitwise = ([t isEqualToString:@"AND"] || [t isEqualToString:@"OR"] || [t isEqualToString:@"XOR"] ||
                          [t isEqualToString:@"MOD"] || [t isEqualToString:@"NOT"] ||
                          [t isEqualToString:@"<<1"] || [t isEqualToString:@">>1"]);
        RoyalButtonStyle st = RoyalButtonStyleGlass;
        if ([t isEqualToString:@"C"] || [t isEqualToString:@"DEL"]) {
            st = RoyalButtonStyleDanger;
        } else if (isPrimaryOp) {
            st = RoyalButtonStylePrimaryGold;
        } else if (isBitwise || [t isEqualToString:@"±"]) {
            st = RoyalButtonStyleChampagne;
        }
        RoyalButton *b = [RoyalButton buttonWithTitle:t style:st frame:CGRectZero];
        b.titleLabel.font = isBitwise ? [RoyalTheme fontMonoBold:14] : [RoyalTheme fontUISemibold:19];
        [b addTarget:self action:@selector(keyTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_keypad addSubview:b];
    }

    [self updateUI];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    if (b.size.width <= 0) return;

    CGFloat pad = 20.0;
    CGFloat w = b.size.width - pad * 2.0;

    _displayCard.frame = CGRectMake(pad, 16.0, w, 90.0);
    [_displayCard viewWithTag:101].frame = CGRectMake(20, 12, MAX(140, w - 120), 12);
    _opBadgeLbl.frame = CGRectMake(w - 110, 10, 90, 18);
    _displayLbl.frame = CGRectMake(20, 28, w - 40, 54);

    _basesCard.frame = CGRectMake(pad, 116.0, w, 38.0);
    _basesLbl.frame = CGRectMake(14, 0, w - 28, 38.0);

    CGFloat topY = 166.0;
    CGFloat kh = MAX(200.0, b.size.height - topY - 88.0); // Clear floating dock cleanly
    _keypad.frame = CGRectMake(pad, topY, w, kh);

    NSArray *btns = _keypad.subviews;
    CGFloat gap = 10.0;
    CGFloat bw = (w - gap * 4.0) / 5.0;
    CGFloat bh = (kh - gap * 4.0) / 5.0;
    for (NSUInteger i = 0; i < btns.count; i++) {
        NSInteger r = (NSInteger)(i / 5);
        NSInteger c = (NSInteger)(i % 5);
        [[btns objectAtIndex:i] setFrame:CGRectMake(c * (bw + gap), r * (bh + gap), bw, bh)];
    }
}

- (void)keyTapped:(UIButton *)sender {
    NSString *k = [sender titleForState:UIControlStateNormal];
    if ([k isEqualToString:@"C"]) {
        _acc = 0; _cur = 0; [_op release]; _op = nil; _clearNext = NO;
    } else if ([k isEqualToString:@"DEL"]) {
        _cur = _cur / 10;
    } else if ([k isEqualToString:@"±"]) {
        _cur = -_cur;
    } else if ([k isEqualToString:@"NOT"]) {
        _cur = ~_cur;
    } else if ([k isEqualToString:@"<<1"]) {
        _cur = _cur << 1;
    } else if ([k isEqualToString:@">>1"]) {
        _cur = _cur >> 1;
    } else if ([k isEqualToString:@"+"] || [k isEqualToString:@"-"] || [k isEqualToString:@"*"] ||
               [k isEqualToString:@"/"] || [k isEqualToString:@"MOD"] ||
               [k isEqualToString:@"AND"] || [k isEqualToString:@"OR"] || [k isEqualToString:@"XOR"]) {
        [self evaluatePending];
        _acc = _cur;
        [_op release];
        _op = [k copy];
        _clearNext = YES;
    } else if ([k isEqualToString:@"="]) {
        [RoyalSoundFeedback playConfirm];
        [self evaluatePending];
        [_op release];
        _op = nil;
        _clearNext = YES;
    } else {
        if (_clearNext) { _cur = 0; _clearNext = NO; }
        if (_cur <= 999999999999LL && _cur >= -999999999999LL) {
            _cur = _cur * 10 + [k longLongValue];
        }
    }
    [self updateUI];
}

- (void)evaluatePending {
    if (!_op) return;
    if ([_op isEqualToString:@"+"]) _cur = _acc + _cur;
    else if ([_op isEqualToString:@"-"]) _cur = _acc - _cur;
    else if ([_op isEqualToString:@"*"]) _cur = _acc * _cur;
    else if ([_op isEqualToString:@"/"] && _cur != 0) _cur = _acc / _cur;
    else if ([_op isEqualToString:@"MOD"] && _cur != 0) _cur = _acc % _cur;
    else if ([_op isEqualToString:@"AND"]) _cur = _acc & _cur;
    else if ([_op isEqualToString:@"OR"]) _cur = _acc | _cur;
    else if ([_op isEqualToString:@"XOR"]) _cur = _acc ^ _cur;
}

- (void)updateUI {
    _displayLbl.text = [NSString stringWithFormat:@"%lld", _cur];
    _opBadgeLbl.text = _op ? _op : @"";
    unsigned long long u = (unsigned long long)_cur;
    NSMutableString *bin = [NSMutableString string];
    for (int i = 15; i >= 0; i--) {
        [bin appendString:((u >> i) & 1) ? @"1" : @"0"];
        if (i % 4 == 0 && i > 0) [bin appendString:@" "];
    }
    _basesLbl.text = [NSString stringWithFormat:@"HEX 0x%llX  ·  OCT 0%llo  ·  BIN %@", u, u, bin];
}

@end
