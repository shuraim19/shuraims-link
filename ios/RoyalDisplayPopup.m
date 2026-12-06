#import "RoyalDisplayPopup.h"
#import "RoyalIcon.h"

@interface RoyalDisplayPopup () {
    id<RoyalDisplayPopupDelegate> _delegate; // weak
    UIView *_scrim;
    RoyalGlassView *_card;
    UIButton *_extendCard;
    UIButton *_mirrorCard;
    RoyalButton *_cancelBtn;
}
@end

@implementation RoyalDisplayPopup

+ (RoyalDisplayPopup *)showInView:(UIView *)parentView delegate:(id<RoyalDisplayPopupDelegate>)delegate {
    if (!parentView) return nil;
    RoyalDisplayPopup *popup = [[RoyalDisplayPopup alloc] initWithFrame:parentView.bounds delegate:delegate];
    popup.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [parentView addSubview:popup];
    [popup animateIn];
    return [popup autorelease];
}

- (id)initWithFrame:(CGRect)frame delegate:(id<RoyalDisplayPopupDelegate>)delegate {
    self = [super initWithFrame:frame];
    if (self) {
        _delegate = delegate;
        self.backgroundColor = [UIColor clearColor];

        _scrim = [[UIView alloc] initWithFrame:self.bounds];
        _scrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _scrim.backgroundColor = [UIColor colorWithRed:0.102 green:0.086 blue:0.071 alpha:0.46];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(cancelTapped)];
        [_scrim addGestureRecognizer:tap];
        [tap release];
        [self addSubview:_scrim];
        [_scrim release];

        _card = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleElevated];
        _card.cornerRadius = 22.0;
        [self addSubview:_card];
        [_card release];

        UILabel *eyebrow = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(28, 22, 400, 16) text:@"DISPLAY ENGINE · MACBOOK BRIDGE"];
        eyebrow.tag = 101;
        [_card addSubview:eyebrow];

        UILabel *title = [RoyalTheme labelWithFrame:CGRectMake(28, 38, 420, 32)
                                               font:[RoyalTheme fontSerifDisplay:26]
                                              color:[RoyalTheme textPrimary]];
        title.text = @"Select Display Mode";
        title.tag = 102;
        [_card addSubview:title];

        UILabel *sub = [RoyalTheme labelWithFrame:CGRectMake(28, 72, 480, 20)
                                             font:[RoyalTheme fontUIRegular:13.5]
                                            color:[RoyalTheme textSecondary]];
        sub.text = @"Streaming remains idle until you choose a display configuration.";
        sub.tag = 103;
        [_card addSubview:sub];

        _extendCard = [self buildOptionCardWithTitle:@"Extended Display"
                                             subtitle:@"Creates a second virtual monitor beside your MacBook screen with multitouch."
                                                 badge:@"SECOND MONITOR"
                                                 icon:RoyalIconDisplayExtend
                                                  tag:1];
        [_extendCard addTarget:self action:@selector(optionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_card addSubview:_extendCard];

        _mirrorCard = [self buildOptionCardWithTitle:@"Mirrored Display"
                                             subtitle:@"Mirrors your primary MacBook desktop directly with instant touch input."
                                                 badge:@"PRIMARY MIRROR"
                                                 icon:RoyalIconDisplayMirror
                                                  tag:2];
        [_mirrorCard addTarget:self action:@selector(optionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_card addSubview:_mirrorCard];

        _cancelBtn = [RoyalButton buttonWithTitle:@"Cancel" style:RoyalButtonStyleChampagne frame:CGRectZero];
        [_cancelBtn addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
        [_card addSubview:_cancelBtn];
    }
    return self;
}

- (UIButton *)buildOptionCardWithTitle:(NSString *)title
                              subtitle:(NSString *)subtitle
                                 badge:(NSString *)badge
                                  icon:(RoyalIconType)iconType
                                   tag:(NSInteger)tag {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.tag = tag;
    btn.backgroundColor = [UIColor colorWithRed:0.992 green:0.980 blue:0.957 alpha:0.92];
    btn.layer.cornerRadius = 16.0;
    btn.layer.borderWidth = 1.2;
    btn.layer.borderColor = [RoyalTheme borderGold].CGColor;

    UIView *iconCircle = [[UIView alloc] initWithFrame:CGRectMake(18, 22, 54, 54)];
    iconCircle.backgroundColor = [RoyalTheme bgChampagne];
    iconCircle.layer.cornerRadius = 14.0;
    iconCircle.layer.borderWidth = 1.0;
    iconCircle.layer.borderColor = [RoyalTheme borderGold].CGColor;
    iconCircle.userInteractionEnabled = NO;
    iconCircle.tag = 201;
    [btn addSubview:iconCircle];
    [iconCircle release];

    UIImageView *iv = [RoyalIcon iconView:iconType size:30.0 color:[RoyalTheme accentGoldDeep]];
    iv.frame = CGRectMake(12, 12, 30, 30);
    [iconCircle addSubview:iv];

    UILabel *b = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(88, 18, 180, 14) text:badge];
    b.userInteractionEnabled = NO;
    b.tag = 202;
    [btn addSubview:b];

    UILabel *t = [RoyalTheme labelWithFrame:CGRectMake(88, 34, 240, 26)
                                       font:[RoyalTheme fontSerifDisplay:19]
                                      color:[RoyalTheme textPrimary]];
    t.text = title;
    t.userInteractionEnabled = NO;
    t.tag = 203;
    [btn addSubview:t];

    UILabel *s = [RoyalTheme labelWithFrame:CGRectMake(88, 60, 260, 36)
                                       font:[RoyalTheme fontUIRegular:12.5]
                                      color:[RoyalTheme textSecondary]];
    s.text = subtitle;
    s.numberOfLines = 2;
    s.userInteractionEnabled = NO;
    s.tag = 204;
    [btn addSubview:s];

    UIImageView *chev = [RoyalIcon iconView:RoyalIconChevronRight size:16.0 color:[RoyalTheme accentGold]];
    chev.tag = 205;
    [btn addSubview:chev];

    [btn addTarget:self action:@selector(cardTouchDown:) forControlEvents:UIControlEventTouchDown];
    [btn addTarget:self action:@selector(cardTouchUp:)
  forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    return btn;
}

- (void)cardTouchDown:(UIButton *)btn {
    [RoyalSoundFeedback playTap];
    [UIView animateWithDuration:[RoyalTheme duration:0.08] animations:^{
        btn.transform = CGAffineTransformMakeScale(0.985, 0.985);
        btn.backgroundColor = [RoyalTheme bgChampagne];
        btn.layer.borderColor = [RoyalTheme accentGold].CGColor;
    }];
}

- (void)cardTouchUp:(UIButton *)btn {
    [UIView animateWithDuration:[RoyalTheme duration:0.16] animations:^{
        btn.transform = CGAffineTransformIdentity;
        btn.backgroundColor = [UIColor colorWithRed:0.992 green:0.980 blue:0.957 alpha:0.92];
        btn.layer.borderColor = [RoyalTheme borderGold].CGColor;
    }];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGFloat cardW = MIN(540.0, b.size.width - 40.0);
    CGFloat cardH = 382.0;
    _card.frame = CGRectMake(floor((b.size.width - cardW) * 0.5),
                             floor((b.size.height - cardH) * 0.5),
                             cardW, cardH);

    CGFloat cw = cardW - 56.0;
    [_card viewWithTag:101].frame = CGRectMake(28, 24, cw, 14);
    [_card viewWithTag:102].frame = CGRectMake(28, 40, cw, 32);
    [_card viewWithTag:103].frame = CGRectMake(28, 74, cw, 20);

    _extendCard.frame = CGRectMake(28, 110, cw, 98);
    _mirrorCard.frame = CGRectMake(28, 220, cw, 98);

    NSArray *cards = [NSArray arrayWithObjects:_extendCard, _mirrorCard, nil];
    for (UIButton *opt in cards) {
        [opt viewWithTag:202].frame = CGRectMake(88, 16, cw - 120, 14);
        [opt viewWithTag:203].frame = CGRectMake(88, 32, cw - 120, 26);
        [opt viewWithTag:204].frame = CGRectMake(88, 58, cw - 120, 34);
        [opt viewWithTag:205].frame = CGRectMake(cw - 32, 41, 16, 16);
    }

    _cancelBtn.frame = CGRectMake(cardW - 144, 330, 116, 36);
}

- (void)animateIn {
    NSTimeInterval d = [RoyalTheme duration:0.24];
    if (d <= 0.0) return;
    _scrim.alpha = 0.0;
    _card.alpha = 0.0;
    _card.transform = CGAffineTransformMakeScale(0.95, 0.95);
    [UIView animateWithDuration:d delay:0.0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        _scrim.alpha = 1.0;
        _card.alpha = 1.0;
        _card.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)dismissAnimated:(BOOL)animated {
    NSTimeInterval d = animated ? [RoyalTheme duration:0.18] : 0.0;
    if (d <= 0.0) {
        [self removeFromSuperview];
        return;
    }
    [UIView animateWithDuration:d delay:0.0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        _scrim.alpha = 0.0;
        _card.alpha = 0.0;
        _card.transform = CGAffineTransformMakeScale(0.96, 0.96);
    } completion:^(BOOL finished) {
        (void)finished;
        [self removeFromSuperview];
    }];
}

- (void)optionTapped:(UIButton *)sender {
    [RoyalSoundFeedback playConfirm];
    NSString *mode = (sender.tag == 1) ? @"extend" : @"mirror";
    id<RoyalDisplayPopupDelegate> del = _delegate;
    _delegate = nil;
    [self dismissAnimated:YES];
    if (del && [del respondsToSelector:@selector(displayPopup:didSelectMode:)]) {
        [del displayPopup:self didSelectMode:mode];
    }
}

- (void)cancelTapped {
    [RoyalSoundFeedback playTap];
    id<RoyalDisplayPopupDelegate> del = _delegate;
    _delegate = nil;
    [self dismissAnimated:YES];
    if (del && [del respondsToSelector:@selector(displayPopupDidCancel:)]) {
        [del displayPopupDidCancel:self];
    }
}

@end
