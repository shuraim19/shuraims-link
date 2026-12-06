#import "RoyalDock.h"
#import "RoyalIcon.h"

@implementation RoyalDock {
    NSArray *_items;
    NSMutableArray *_buttons;
    UIView *_activeBar;
    NSString *_activeKey;
}
@synthesize delegate = _delegate;

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame style:RoyalGlassStyleDock];
    if (self) {
        self.cornerRadius = 26.0;
        _activeKey = [@"overview" copy];
        _items = [[NSArray alloc] initWithObjects:
            [NSDictionary dictionaryWithObjectsAndKeys:@"overview", @"key", @"Overview", @"title", [NSNumber numberWithInteger:RoyalIconOverview], @"icon", nil],
            [NSDictionary dictionaryWithObjectsAndKeys:@"display", @"key", @"Display", @"title", [NSNumber numberWithInteger:RoyalIconDisplay], @"icon", nil],
            [NSDictionary dictionaryWithObjectsAndKeys:@"deck", @"key", @"Deck", @"title", [NSNumber numberWithInteger:RoyalIconControlDeck], @"icon", nil],
            [NSDictionary dictionaryWithObjectsAndKeys:@"terminal", @"key", @"Terminal", @"title", [NSNumber numberWithInteger:RoyalIconTerminal], @"icon", nil],
            [NSDictionary dictionaryWithObjectsAndKeys:@"trackpad", @"key", @"Trackpad", @"title", [NSNumber numberWithInteger:RoyalIconTrackpad], @"icon", nil],
            nil];
        _buttons = [[NSMutableArray alloc] initWithCapacity:_items.count];

        _activeBar = [[UIView alloc] initWithFrame:CGRectZero];
        _activeBar.backgroundColor = [RoyalTheme accentGold];
        _activeBar.layer.cornerRadius = 1.5;
        [self addSubview:_activeBar];

        for (NSUInteger i = 0; i < _items.count; i++) {
            NSDictionary *it = [_items objectAtIndex:i];
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.tag = (NSInteger)i;
            b.layer.cornerRadius = 16.0;
            [b addTarget:self action:@selector(itemDown:) forControlEvents:UIControlEventTouchDown];
            [b addTarget:self action:@selector(itemUp:) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
            [b addTarget:self action:@selector(itemTapped:) forControlEvents:UIControlEventTouchUpInside];

            UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectZero];
            iv.tag = 301;
            iv.contentMode = UIViewContentModeScaleAspectFit;
            iv.userInteractionEnabled = NO;
            [b addSubview:iv];
            [iv release];

            UILabel *lbl = [RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontUISemibold:10.5] color:[RoyalTheme textSecondary]];
            lbl.tag = 302;
            lbl.text = [it objectForKey:@"title"];
            lbl.textAlignment = UITextAlignmentCenter;
            lbl.userInteractionEnabled = NO;
            [b addSubview:lbl];

            [self addSubview:b];
            [_buttons addObject:b];
        }
        [self refreshSelectionAnimated:NO];
    }
    return self;
}

- (void)dealloc {
    [_items release];
    [_buttons release];
    [_activeBar release];
    [_activeKey release];
    [super dealloc];
}

- (CGSize)preferredSizeForContainerWidth:(CGFloat)width {
    CGFloat w = MIN(490.0, MAX(310.0, width - 36.0));
    return CGSizeMake(w, 58.0);
}

- (void)setActiveKey:(NSString *)key {
    if (!key) key = @"overview";
    if ([_activeKey isEqualToString:key]) return;
    [_activeKey release];
    _activeKey = [key copy];
    [self refreshSelectionAnimated:YES];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    if (w <= 0 || _buttons.count == 0) return;

    CGFloat sidePad = 10.0;
    CGFloat slotW = (w - sidePad * 2.0) / (CGFloat)_buttons.count;
    for (NSUInteger i = 0; i < _buttons.count; i++) {
        UIButton *b = [_buttons objectAtIndex:i];
        b.frame = CGRectMake(sidePad + i * slotW, 4.0, slotW, h - 10.0);
        UIImageView *iv = (UIImageView *)[b viewWithTag:301];
        UILabel *lbl = (UILabel *)[b viewWithTag:302];
        iv.frame = CGRectMake(floor((slotW - 20.0) * 0.5), 6.0, 20.0, 20.0);
        lbl.frame = CGRectMake(2.0, 28.0, slotW - 4.0, 14.0);
    }
    [self refreshSelectionAnimated:NO];
}

- (void)refreshSelectionAnimated:(BOOL)animated {
    NSInteger activeIdx = NSNotFound;
    for (NSUInteger i = 0; i < _items.count; i++) {
        NSDictionary *it = [_items objectAtIndex:i];
        NSString *k = [it objectForKey:@"key"];
        BOOL isActive = [k isEqualToString:_activeKey];
        if (isActive) activeIdx = (NSInteger)i;

        UIButton *b = [_buttons objectAtIndex:i];
        UIImageView *iv = (UIImageView *)[b viewWithTag:301];
        UILabel *lbl = (UILabel *)[b viewWithTag:302];
        RoyalIconType iconType = (RoyalIconType)[[it objectForKey:@"icon"] integerValue];
        UIColor *ic = isActive ? [RoyalTheme accentGoldDeep] : [RoyalTheme textSecondary];
        iv.image = [RoyalIcon icon:iconType size:20.0 color:ic];
        lbl.textColor = isActive ? [RoyalTheme textPrimary] : [RoyalTheme textSecondary];
        b.backgroundColor = isActive ? [UIColor colorWithRed:0.918 green:0.894 blue:0.843 alpha:0.88] : [UIColor clearColor];
    }

    NSTimeInterval d = animated ? [RoyalTheme duration:0.20] : 0.0;
    void (^moveBar)(void) = ^{
        if (activeIdx != NSNotFound && activeIdx < (NSInteger)_buttons.count) {
            UIButton *b = [_buttons objectAtIndex:(NSUInteger)activeIdx];
            _activeBar.alpha = 1.0;
            _activeBar.frame = CGRectMake(CGRectGetMidX(b.frame) - 11.0, self.bounds.size.height - 5.5, 22.0, 3.0);
        } else {
            _activeBar.alpha = 0.0;
        }
    };
    if (d > 0.0) {
        [UIView animateWithDuration:d delay:0 options:UIViewAnimationOptionCurveEaseOut animations:moveBar completion:nil];
    } else {
        moveBar();
    }
}

- (void)itemDown:(UIButton *)sender {
    [RoyalSoundFeedback playTap];
    [UIView animateWithDuration:[RoyalTheme duration:0.08] animations:^{
        sender.transform = CGAffineTransformMakeScale(0.95, 0.95);
    }];
}

- (void)itemUp:(UIButton *)sender {
    [UIView animateWithDuration:[RoyalTheme duration:0.14] animations:^{
        sender.transform = CGAffineTransformIdentity;
    }];
}

- (void)itemTapped:(UIButton *)sender {
    [self itemUp:sender];
    if (sender.tag < 0 || sender.tag >= (NSInteger)_items.count) return;
    NSString *key = [[_items objectAtIndex:(NSUInteger)sender.tag] objectForKey:@"key"];
    if (_delegate && [_delegate respondsToSelector:@selector(royalDock:didSelectKey:)]) {
        [_delegate royalDock:self didSelectKey:key];
    }
}

@end
