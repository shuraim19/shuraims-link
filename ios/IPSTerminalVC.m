#import "IPSTerminalVC.h"
#import "IPSHubClient.h"
#import "RoyalTheme.h"
#import "RoyalIcon.h"

@interface IPSTerminalVC () <UITextFieldDelegate>
@end

@implementation IPSTerminalVC {
    RoyalGlassView *_headerCard;
    UISegmentedControl *_modeSeg;
    RoyalGlassView *_toolbarCard;
    UIView *_quickBar;
    UITextView *_outputView;
    UIView *_promptRow;
    UILabel *_promptGlyph;
    UITextField *_cmdField;
    RoyalButton *_runBtn;
    NSMutableString *_transcript;
    NSString *_cwd;
}

- (void)dealloc {
    [_headerCard release];
    [_modeSeg release];
    [_toolbarCard release];
    [_quickBar release];
    [_outputView release];
    [_promptRow release];
    [_promptGlyph release];
    [_cmdField release];
    [_runBtn release];
    [_transcript release];
    [_cwd release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Terminal";
    self.view.backgroundColor = [UIColor clearColor];
    _transcript = [[NSMutableString alloc] initWithString:@"LINK by Shuraim · Authenticated MacBook Shell\nReady for commands below.\n\n"];
    _cwd = [@"~/Projects" copy];

    _headerCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    [self.view addSubview:_headerCard];

    UILabel *eb = [RoyalTheme eyebrowLabelWithFrame:CGRectZero text:@"HOST COMMAND BRIDGE"];
    eb.tag = 101;
    [_headerCard addSubview:eb];

    UILabel *title = [RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontSerifDisplay:23] color:[RoyalTheme textPrimary]];
    title.text = @"Terminal";
    title.tag = 102;
    [_headerCard addSubview:title];

    _modeSeg = [[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"MacBook Shell", @"iPad SSH Guide", nil]];
    _modeSeg.selectedSegmentIndex = 0;
    _modeSeg.tintColor = [RoyalTheme accentGold];
    if ([_modeSeg respondsToSelector:@selector(setTitleTextAttributes:forState:)]) {
        NSDictionary *norm = [NSDictionary dictionaryWithObject:[RoyalTheme textPrimary] forKey:UITextAttributeTextColor];
        NSDictionary *sel = [NSDictionary dictionaryWithObject:[RoyalTheme textOnGold] forKey:UITextAttributeTextColor];
        [_modeSeg setTitleTextAttributes:norm forState:UIControlStateNormal];
        [_modeSeg setTitleTextAttributes:sel forState:UIControlStateSelected];
    }
    [_modeSeg addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
    [_headerCard addSubview:_modeSeg];

    // Frosted champagne toolbar card
    _toolbarCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStylePanel];
    [self.view addSubview:_toolbarCard];

    _quickBar = [[UIView alloc] initWithFrame:CGRectZero];
    [_toolbarCard addSubview:_quickBar];

    NSArray *chips = [NSArray arrayWithObjects:@"ls -la", @"git status", @"uname -a", @"df -h", @"ip a", @"free -h", @"clear", nil];
    for (NSUInteger i = 0; i < chips.count; i++) {
        NSString *cmd = [chips objectAtIndex:i];
        RoyalButtonStyle st = [cmd isEqualToString:@"clear"] ? RoyalButtonStyleDanger : RoyalButtonStyleChampagne;
        RoyalButton *b = [RoyalButton buttonWithTitle:cmd style:st frame:CGRectZero];
        b.titleLabel.font = [RoyalTheme fontMonoBold:11.5];
        [b addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_quickBar addSubview:b];
    }

    _promptRow = [[UIView alloc] initWithFrame:CGRectZero];
    _promptRow.backgroundColor = [RoyalTheme bgWalnut];
    _promptRow.layer.cornerRadius = 10.0;
    _promptRow.layer.borderWidth = 1.0;
    _promptRow.layer.borderColor = [RoyalTheme borderGoldStrong].CGColor;
    [_toolbarCard addSubview:_promptRow];

    _promptGlyph = [[RoyalTheme labelWithFrame:CGRectMake(12, 0, 18, 38) font:[RoyalTheme fontMonoBold:15] color:[RoyalTheme accentGold]] retain];
    _promptGlyph.text = @"$";
    [_promptRow addSubview:_promptGlyph];

    _cmdField = [[UITextField alloc] initWithFrame:CGRectZero];
    _cmdField.backgroundColor = [UIColor clearColor];
    _cmdField.textColor = [RoyalTheme textOnDark];
    _cmdField.font = [RoyalTheme fontMono:13.5];
    _cmdField.placeholder = @"Type host bash command…";
    _cmdField.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    _cmdField.autocorrectionType = UITextAutocorrectionTypeNo;
    _cmdField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _cmdField.keyboardAppearance = UIKeyboardAppearanceAlert;
    _cmdField.delegate = self;
    _cmdField.returnKeyType = UIReturnKeyGo;
    [_promptRow addSubview:_cmdField];

    _runBtn = [[RoyalButton buttonWithTitle:@"Run" icon:RoyalIconTerminal style:RoyalButtonStylePrimaryGold frame:CGRectZero] retain];
    [_runBtn addTarget:self action:@selector(runTapped) forControlEvents:UIControlEventTouchUpInside];
    [_toolbarCard addSubview:_runBtn];

    // Walnut/Espresso dark surface terminal canvas for maximum monospace contrast
    _outputView = [[UITextView alloc] initWithFrame:CGRectZero];
    _outputView.backgroundColor = [RoyalTheme bgTerminal];
    _outputView.textColor = [RoyalTheme textOnDark];
    _outputView.font = [RoyalTheme fontMono:13];
    _outputView.editable = NO;
    _outputView.layer.cornerRadius = 14.0;
    _outputView.layer.borderWidth = 1.2;
    _outputView.layer.borderColor = [RoyalTheme borderGoldStrong].CGColor;
    _outputView.text = _transcript;
    [self.view addSubview:_outputView];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    if (b.size.width <= 0) return;

    CGFloat pad = 18.0;
    CGFloat cw = b.size.width - pad * 2.0;
    BOOL wide = (cw > 580.0);

    CGFloat hdrH = wide ? 64.0 : 102.0;
    _headerCard.frame = CGRectMake(pad, 14.0, cw, hdrH);
    [_headerCard viewWithTag:101].frame = CGRectMake(18, 11, 210, 12);
    [_headerCard viewWithTag:102].frame = CGRectMake(18, 24, 210, 28);
    if (wide) {
        _modeSeg.frame = CGRectMake(cw - 318, 16, 300, 32);
    } else {
        _modeSeg.frame = CGRectMake(16, 60, cw - 32, 32);
    }

    CGFloat tbY = 14.0 + hdrH + 10.0;
    CGFloat tbH = 98.0;
    _toolbarCard.frame = CGRectMake(pad, tbY, cw, tbH);

    _quickBar.frame = CGRectMake(12, 10, cw - 24, 32);
    NSArray *subs = _quickBar.subviews;
    CGFloat qbW = _quickBar.bounds.size.width;
    CGFloat chipW = (qbW - (subs.count - 1) * 6.0) / subs.count;
    for (NSUInteger i = 0; i < subs.count; i++) {
        [[subs objectAtIndex:i] setFrame:CGRectMake(i * (chipW + 6.0), 0, chipW, 32)];
    }

    _promptRow.frame = CGRectMake(12, 50, cw - 116, 38);
    _promptGlyph.frame = CGRectMake(12, 0, 18, 38);
    _cmdField.frame = CGRectMake(32, 0, MAX(60, _promptRow.bounds.size.width - 42), 38);
    _runBtn.frame = CGRectMake(cw - 96, 50, 84, 38);

    CGFloat outY = tbY + tbH + 10.0;
    _outputView.frame = CGRectMake(pad, outY, cw, MAX(120.0, b.size.height - outY - 86.0));
}

- (void)modeChanged {
    [RoyalSoundFeedback playTap];
    if (_modeSeg.selectedSegmentIndex == 0) {
        _outputView.text = _transcript;
        _cmdField.enabled = YES;
        _runBtn.enabled = YES;
    } else {
        _cmdField.enabled = NO;
        _runBtn.enabled = NO;
        BOOL hasSSH = [[NSFileManager defaultManager] fileExistsAtPath:@"/usr/bin/ssh"];
        BOOL hasSSHD = [[NSFileManager defaultManager] fileExistsAtPath:@"/usr/sbin/sshd"];
        BOOL hasPy = [[NSFileManager defaultManager] fileExistsAtPath:@"/usr/bin/python"] ||
                     [[NSFileManager defaultManager] fileExistsAtPath:@"/usr/bin/python3"];
        _outputView.text = [NSString stringWithFormat:
            @"NATIVE IPAD (iOS 10.3.4 ARMv7s) COMPUTING & SSH REPORT\n"
            @"======================================================\n\n"
            @"Detected on-device binaries (from LINK sandbox probe):\n"
            @"  /usr/bin/ssh   : %@\n"
            @"  /usr/sbin/sshd : %@\n"
            @"  Python binary  : %@\n\n"
            @"Recommended Native Jailbroken iPad Terminal & SSH Setup:\n"
            @"1. OpenSSH server is active over USB (`inetcat 22` from Ubuntu host).\n"
            @"2. For an interactive on-device VT100 terminal on iOS 10.3.4 (32-bit),\n"
            @"   install NewTerm 2 or MTerminal from Cydia/trusted repo.\n"
            @"3. To SSH from iPad back to your MacBook Pro over Wi-Fi:\n"
            @"   ssh shuraim@shuraimsMacBookPro.local\n"
            @"4. Switch back to 'MacBook Shell' above to run authenticated\n"
            @"   host commands directly over the USB Hub bridge without SSH.",
            hasSSH ? @"Present" : @"Not visible/not installed",
            hasSSHD ? @"Present" : @"Not visible/not installed",
            hasPy ? @"Present" : @"Not installed"];
    }
}

- (void)chipTapped:(UIButton *)sender {
    NSString *cmd = [sender titleForState:UIControlStateNormal];
    if ([cmd isEqualToString:@"clear"]) {
        [_transcript setString:@""];
        _outputView.text = @"";
        return;
    }
    _cmdField.text = cmd;
    [self runTapped];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    (void)textField;
    [self runTapped];
    return YES;
}

- (void)runTapped {
    NSString *cmd = [_cmdField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (cmd.length == 0) return;
    _cmdField.text = @"";
    [_cmdField resignFirstResponder];

    [_transcript appendFormat:@"%@ $ %@\n", _cwd, cmd];
    _outputView.text = _transcript;

    [[IPSHubClient shared] post:@"/api/v1/terminal/exec" json:[NSDictionary dictionaryWithObject:cmd forKey:@"command"] completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *err) {
        (void)status; (void)raw;
        if (json) {
            NSString *newCwd = [json objectForKey:@"cwd"];
            if (newCwd.length > 0) {
                [_cwd release];
                _cwd = [newCwd copy];
            }
            NSString *out = [json objectForKey:@"output"] ?: @"";
            if (out.length > 0) [_transcript appendFormat:@"%@\n", out];
            if ([json objectForKey:@"error"]) [_transcript appendFormat:@"Error: %@\n", [json objectForKey:@"error"]];
        } else {
            [_transcript appendFormat:@"Hub Error: %@\n", err.localizedDescription];
        }
        _outputView.text = _transcript;
        if (_outputView.text.length > 0) {
            [_outputView scrollRangeToVisible:NSMakeRange(_outputView.text.length - 1, 1)];
        }
    }];
}

@end
