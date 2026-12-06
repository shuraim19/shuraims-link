#import "IPSControlDeckVC.h"
#import "IPSHubClient.h"
#import "RoyalTheme.h"
#import "RoyalIcon.h"
#import <QuartzCore/QuartzCore.h>

@interface IPSControlDeckVC () <UIAlertViewDelegate>
@end

@implementation IPSControlDeckVC {
    RoyalGlassView *_headerCard;
    RoyalButton *_addBtn;
    UISegmentedControl *_categoryCtrl;
    UIScrollView *_grid;
    RoyalGlassView *_outputCard;
    UILabel *_outputLabel;
    NSArray *_buttons;
    NSString *_selectedCategory;
    NSString *_pendingConfirmID;
    UIAlertView *_confirmAlert;
    UIAlertView *_addAlert;
}

- (void)dealloc {
    [_headerCard release];
    [_addBtn release];
    [_categoryCtrl release];
    [_grid release];
    [_outputCard release];
    [_outputLabel release];
    [_buttons release];
    [_selectedCategory release];
    [_pendingConfirmID release];
    _confirmAlert.delegate = nil;
    [_confirmAlert release];
    _addAlert.delegate = nil;
    [_addAlert release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Control Deck";
    self.view.backgroundColor = [UIColor clearColor];
    _selectedCategory = [@"All" copy];

    _headerCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    [self.view addSubview:_headerCard];

    UILabel *eyebrow = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(18, 12, 300, 12) text:@"PROGRAMMABLE HOST DECK"];
    eyebrow.tag = 101;
    [_headerCard addSubview:eyebrow];

    UILabel *title = [RoyalTheme labelWithFrame:CGRectMake(18, 25, 300, 28)
                                           font:[RoyalTheme fontSerifDisplay:23]
                                          color:[RoyalTheme textPrimary]];
    title.text = @"Control Deck";
    title.tag = 102;
    [_headerCard addSubview:title];

    _addBtn = [[RoyalButton buttonWithTitle:@"Custom Action" icon:RoyalIconPlus style:RoyalButtonStylePrimaryGold frame:CGRectZero] retain];
    [_addBtn addTarget:self action:@selector(addCustomTapped) forControlEvents:UIControlEventTouchUpInside];
    [_headerCard addSubview:_addBtn];

    NSArray *cats = [NSArray arrayWithObjects:@"All", @"Apps", @"Dev", @"System", @"Media", @"Power", @"Custom", nil];
    _categoryCtrl = [[UISegmentedControl alloc] initWithItems:cats];
    _categoryCtrl.selectedSegmentIndex = 0;
    _categoryCtrl.tintColor = [RoyalTheme accentGold];
    if ([_categoryCtrl respondsToSelector:@selector(setTitleTextAttributes:forState:)]) {
        NSDictionary *norm = [NSDictionary dictionaryWithObject:[RoyalTheme textPrimary] forKey:UITextAttributeTextColor];
        NSDictionary *sel = [NSDictionary dictionaryWithObject:[RoyalTheme textOnGold] forKey:UITextAttributeTextColor];
        [_categoryCtrl setTitleTextAttributes:norm forState:UIControlStateNormal];
        [_categoryCtrl setTitleTextAttributes:sel forState:UIControlStateSelected];
    }
    [_categoryCtrl addTarget:self action:@selector(categoryChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_categoryCtrl];

    _grid = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _grid.alwaysBounceVertical = YES;
    [self.view addSubview:_grid];

    _outputCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleEspresso];
    _outputCard.cornerRadius = 12.0;
    [self.view addSubview:_outputCard];

    _outputLabel = [[RoyalTheme labelWithFrame:CGRectZero
                                          font:[RoyalTheme fontMono:12]
                                         color:[RoyalTheme textOnDark]] retain];
    _outputLabel.textAlignment = UITextAlignmentLeft;
    _outputLabel.text = @"Ready. Tap any host command tile to trigger an authenticated action.";
    _outputLabel.numberOfLines = 2;
    [_outputCard addSubview:_outputLabel];

    [self loadDeck];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    if (b.size.width <= 0) return;
    CGFloat pad = 18.0;
    CGFloat cw = b.size.width - pad * 2.0;

    _headerCard.frame = CGRectMake(pad, 14.0, cw, 64.0);
    [_headerCard viewWithTag:101].frame = CGRectMake(18, 11, MAX(120, cw - 190), 12);
    [_headerCard viewWithTag:102].frame = CGRectMake(18, 24, MAX(120, cw - 190), 28);
    _addBtn.frame = CGRectMake(cw - 154, 14, 138, 36);

    _categoryCtrl.frame = CGRectMake(pad, 88.0, cw, 34.0);

    // Reserve clean clearance above bottom Floating Glass Dock (74pt + output bar)
    CGFloat outH = 44.0;
    CGFloat bottomSafe = 86.0;
    _outputCard.frame = CGRectMake(pad, b.size.height - bottomSafe - outH, cw, outH);
    _outputLabel.frame = CGRectMake(14, 4, cw - 28, outH - 8);

    CGFloat gridTop = 132.0;
    _grid.frame = CGRectMake(0, gridTop, b.size.width, MAX(80.0, _outputCard.frame.origin.y - gridTop - 8.0));
    [self layoutButtons];
}

- (void)loadDeck {
    [[IPSHubClient shared] get:@"/api/v1/deck" completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *err) {
        (void)raw;
        if (status == 200 && [[json objectForKey:@"ok"] boolValue]) {
            [_buttons release];
            _buttons = [[json objectForKey:@"buttons"] retain];
            [self layoutButtons];
        } else {
            _outputLabel.text = err ? err.localizedDescription : ([json objectForKey:@"error"] ?: @"Hub not connected");
        }
    }];
}

- (void)categoryChanged {
    [RoyalSoundFeedback playTap];
    NSInteger idx = _categoryCtrl.selectedSegmentIndex;
    NSString *title = [_categoryCtrl titleForSegmentAtIndex:idx];
    [_selectedCategory release];
    _selectedCategory = [title copy];
    [self layoutButtons];
}

- (RoyalIconType)iconForCategory:(NSString *)cat {
    if ([cat isEqualToString:@"Power"])  return RoyalIconPower;
    if ([cat isEqualToString:@"Dev"])    return RoyalIconDevHub;
    if ([cat isEqualToString:@"Media"])  return RoyalIconPlayPause;
    if ([cat isEqualToString:@"Apps"])   return RoyalIconOverview;
    if ([cat isEqualToString:@"System"]) return RoyalIconDashboard;
    return RoyalIconControlDeck;
}

- (void)layoutButtons {
    for (UIView *v in [_grid subviews]) [v removeFromSuperview];
    if (!_buttons) return;

    NSMutableArray *filtered = [NSMutableArray array];
    for (NSDictionary *b in _buttons) {
        NSString *cat = [b objectForKey:@"category"] ?: @"Custom";
        if ([_selectedCategory isEqualToString:@"All"] || [cat isEqualToString:_selectedCategory]) {
            [filtered addObject:b];
        }
    }

    CGFloat w = _grid.bounds.size.width;
    if (w <= 0) return;
    NSInteger cols = (w > 820) ? 4 : ((w > 520) ? 3 : 2);
    CGFloat pad = 18.0;
    CGFloat gap = 12.0;
    CGFloat btnW = floor((w - pad * 2.0 - gap * (cols - 1)) / cols);
    CGFloat btnH = 92.0;

    for (NSUInteger i = 0; i < filtered.count; i++) {
        NSDictionary *b = [filtered objectAtIndex:i];
        NSInteger r = (NSInteger)(i / cols);
        NSInteger c = (NSInteger)(i % cols);
        CGRect f = CGRectMake(pad + c * (btnW + gap), 6.0 + r * (btnH + gap), btnW, btnH);

        NSString *cat = [b objectForKey:@"category"] ?: @"Custom";
        BOOL isPower = [cat isEqualToString:@"Power"];
        BOOL requiresConfirm = [[b objectForKey:@"confirm"] boolValue];

        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = f;
        btn.backgroundColor = isPower
            ? [UIColor colorWithRed:0.620 green:0.204 blue:0.176 alpha:0.08]
            : [UIColor colorWithRed:0.996 green:0.988 blue:0.973 alpha:0.91];
        btn.layer.cornerRadius = 13.0;
        btn.layer.borderWidth = 1.0;
        btn.layer.borderColor = isPower
            ? [UIColor colorWithRed:0.620 green:0.204 blue:0.176 alpha:0.38].CGColor
            : [RoyalTheme borderGold].CGColor;
        btn.tag = (NSInteger)[_buttons indexOfObject:b];
        [btn addTarget:self action:@selector(tileTouchDown:) forControlEvents:UIControlEventTouchDown];
        [btn addTarget:self action:@selector(tileTouchUp:) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [btn addTarget:self action:@selector(deckButtonTapped:) forControlEvents:UIControlEventTouchUpInside];

        UIView *iconWrap = [[UIView alloc] initWithFrame:CGRectMake(12, 12, 28, 28)];
        iconWrap.backgroundColor = isPower
            ? [UIColor colorWithRed:0.620 green:0.204 blue:0.176 alpha:0.12]
            : [RoyalTheme bgChampagne];
        iconWrap.layer.cornerRadius = 8.0;
        iconWrap.userInteractionEnabled = NO;
        UIImageView *iv = [RoyalIcon iconView:[self iconForCategory:cat]
                                         size:15.0
                                        color:(isPower ? [RoyalTheme statusDanger] : [RoyalTheme accentGoldDeep])];
        iv.frame = CGRectMake(6.5, 6.5, 15, 15);
        [iconWrap addSubview:iv];
        [btn addSubview:iconWrap];
        [iconWrap release];

        UILabel *catLbl = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(46, 18, btnW - 58, 12) text:cat];
        catLbl.textColor = isPower ? [RoyalTheme statusDanger] : [RoyalTheme textTertiary];
        catLbl.userInteractionEnabled = NO;
        [btn addSubview:catLbl];

        UILabel *titleLbl = [RoyalTheme labelWithFrame:CGRectMake(12, 46, btnW - 24, 24)
                                                  font:[RoyalTheme fontUISemibold:14.5]
                                                 color:(isPower ? [RoyalTheme statusDanger] : [RoyalTheme textPrimary])];
        titleLbl.text = [b objectForKey:@"label"] ?: @"Action";
        titleLbl.adjustsFontSizeToFitWidth = YES;
        titleLbl.minimumScaleFactor = 0.72;
        titleLbl.userInteractionEnabled = NO;
        [btn addSubview:titleLbl];

        if (requiresConfirm) {
            UILabel *cf = [RoyalTheme labelWithFrame:CGRectMake(12, 70, btnW - 24, 14)
                                                font:[RoyalTheme fontUIRegular:10]
                                               color:(isPower ? [RoyalTheme statusDanger] : [RoyalTheme accentGoldDeep])];
            cf.text = isPower ? @"Confirmation Required · Destructive" : @"Requires Confirmation";
            cf.userInteractionEnabled = NO;
            [btn addSubview:cf];
        }

        [_grid addSubview:btn];
    }

    NSInteger rows = (NSInteger)((filtered.count + cols - 1) / cols);
    _grid.contentSize = CGSizeMake(w, MAX(180.0, 12.0 + rows * (btnH + gap)));
}

- (void)tileTouchDown:(UIButton *)btn {
    [RoyalSoundFeedback playTap];
    [UIView animateWithDuration:[RoyalTheme duration:0.08] animations:^{
        btn.transform = CGAffineTransformMakeScale(0.98, 0.98);
    }];
}

- (void)tileTouchUp:(UIButton *)btn {
    [UIView animateWithDuration:[RoyalTheme duration:0.14] animations:^{
        btn.transform = CGAffineTransformIdentity;
    }];
}

- (void)deckButtonTapped:(UIButton *)sender {
    [self tileTouchUp:sender];
    if (!_buttons || sender.tag < 0 || sender.tag >= (NSInteger)_buttons.count) return;
    NSDictionary *b = [_buttons objectAtIndex:(NSUInteger)sender.tag];
    NSString *bid = [b objectForKey:@"id"];
    if ([[b objectForKey:@"confirm"] boolValue]) {
        [_pendingConfirmID release];
        _pendingConfirmID = [bid copy];
        [_confirmAlert release];
        _confirmAlert = [[UIAlertView alloc] initWithTitle:@"Confirm Host Action"
                                                   message:[NSString stringWithFormat:@"Execute '%@' on MacBook Pro?", [b objectForKey:@"label"]]
                                                  delegate:self
                                         cancelButtonTitle:@"Cancel"
                                         otherButtonTitles:@"Execute", nil];
        [_confirmAlert show];
        return;
    }
    [self executeButtonID:bid confirmed:NO];
}

- (void)executeButtonID:(NSString *)bid confirmed:(BOOL)confirmed {
    _outputLabel.text = @"Executing command on MacBook…";
    NSDictionary *body = [NSDictionary dictionaryWithObjectsAndKeys:
        bid, @"button_id",
        [NSNumber numberWithBool:confirmed], @"confirmed",
        nil];
    [[IPSHubClient shared] post:@"/api/v1/deck/exec" json:body completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *err) {
        (void)status; (void)raw;
        if ([[json objectForKey:@"ok"] boolValue]) {
            [RoyalSoundFeedback playConfirm];
            NSString *out = [json objectForKey:@"output"];
            _outputLabel.text = out.length > 0 ? out : @"Completed cleanly.";
        } else {
            _outputLabel.text = [json objectForKey:@"error"] ?: err.localizedDescription ?: @"Action failed";
        }
    }];
}

- (void)addCustomTapped {
    [_addAlert release];
    _addAlert = [[UIAlertView alloc] initWithTitle:@"Add Approved Command"
                                           message:@"Enter label & command (allowed: python3, pytest, npm run, make, git status, uname, uptime)"
                                          delegate:self
                                 cancelButtonTitle:@"Cancel"
                                 otherButtonTitles:@"Save", nil];
    _addAlert.alertViewStyle = UIAlertViewStyleLoginAndPasswordInput;
    UITextField *lblF = [_addAlert textFieldAtIndex:0];
    lblF.placeholder = @"Button Label (e.g. Check Uptime)";
    UITextField *cmdF = [_addAlert textFieldAtIndex:1];
    cmdF.secureTextEntry = NO;
    cmdF.placeholder = @"Command (e.g. uptime)";
    [_addAlert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (alertView == _confirmAlert) {
        if (buttonIndex != alertView.cancelButtonIndex && _pendingConfirmID) {
            [self executeButtonID:_pendingConfirmID confirmed:YES];
        }
        [_pendingConfirmID release];
        _pendingConfirmID = nil;
    } else if (alertView == _addAlert) {
        if (buttonIndex != alertView.cancelButtonIndex) {
            NSString *lbl = [[alertView textFieldAtIndex:0].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSString *cmd = [[alertView textFieldAtIndex:1].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (lbl.length > 0 && cmd.length > 0) {
                NSMutableArray *updated = [NSMutableArray arrayWithArray:_buttons ?: [NSArray array]];
                NSDictionary *newBtn = [NSDictionary dictionaryWithObjectsAndKeys:
                    [NSString stringWithFormat:@"custom_%ld", (long)time(NULL)], @"id",
                    lbl, @"label",
                    @"bolt", @"icon",
                    @"Custom", @"category",
                    @"approved_cmd", @"action",
                    [NSDictionary dictionaryWithObject:cmd forKey:@"command"], @"args",
                    [NSNumber numberWithBool:YES], @"confirm",
                    nil];
                [updated addObject:newBtn];
                [[IPSHubClient shared] post:@"/api/v1/deck" json:[NSDictionary dictionaryWithObject:updated forKey:@"buttons"] completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *err) {
                    (void)raw; (void)err;
                    if (status == 200 && [[json objectForKey:@"ok"] boolValue]) {
                        [_buttons release];
                        _buttons = [[json objectForKey:@"buttons"] retain];
                        [self layoutButtons];
                        _outputLabel.text = [NSString stringWithFormat:@"Saved '%@'", lbl];
                    }
                }];
            }
        }
    }
}

@end
