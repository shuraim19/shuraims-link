#import "IPSLauncherViewController.h"
#import "RoyalTheme.h"
#import "RoyalIcon.h"
#import "RoyalDock.h"
#import "RoyalDisplayPopup.h"
#import "IPSOverviewVC.h"
#import "IPSViewController.h"
#import "IPSControlDeckVC.h"
#import "IPSSystemDashboardVC.h"
#import "IPSDevHubVC.h"
#import "IPSTerminalVC.h"
#import "IPSInputVC.h"
#import "IPSCameraVC.h"
#import "IPSNetLabVC.h"
#import "IPSCalculatorVC.h"
#import "IPSPomodoroVC.h"
#import "IPSSpotifyVC.h"
#import "IPSHubClient.h"

@interface IPSLauncherViewController () <RoyalDockDelegate, RoyalDisplayPopupDelegate, IPSOverviewDelegate, UIAlertViewDelegate>
@end

@implementation IPSLauncherViewController {
    uint16_t _wifiPort;
    uint16_t _usbPort;

    RoyalBackdropView *_backdrop;
    UIView *_workspaceContainer;
    UIView *_portraitTopBar;
    RoyalButton *_menuBtn;
    UILabel *_portraitTitleLbl;
    UIButton *_portraitSoundBtn;
    UIView *_contentHostView;

    UIView *_drawerScrim;
    RoyalGlassView *_sidebarView;
    UIScrollView *_sidebarScroll;
    UIView *_sidebarHeader;
    UIView *_sidebarFooter;
    RoyalStatusPill *_sidebarStatusPill;
    UIButton *_sidebarSoundBtn;

    RoyalDock *_dock;
    RoyalDisplayPopup *_displayPopup;
    UIAlertView *_pairAlert;

    NSArray *_sidebarSections;
    NSMutableDictionary *_sidebarButtons;
    NSString *_activeKey;
    UIViewController *_currentVC;
    BOOL _portraitSidebarOpen;

    UIView *_launchOverlay;
    BOOL _didPlayLaunch;
    BOOL _inDisplayPerformanceMode;
    NSString *_suspendedModuleKey;
}

- (id)initWithWifiPort:(uint16_t)wifiPort usbPort:(uint16_t)usbPort {
    self = [super init];
    if (self) {
        _wifiPort = wifiPort;
        _usbPort = usbPort;
        _activeKey = [@"overview" copy];
        _sidebarButtons = [[NSMutableDictionary alloc] init];

        _sidebarSections = [[NSArray alloc] initWithObjects:
            [NSDictionary dictionaryWithObjectsAndKeys:
                @"WORKSPACE", @"section",
                [NSArray arrayWithObjects:
                    [NSDictionary dictionaryWithObjectsAndKeys:@"overview", @"key", @"Overview", @"title", [NSNumber numberWithInteger:RoyalIconOverview], @"icon", nil],
                    [NSDictionary dictionaryWithObjectsAndKeys:@"display", @"key", @"Display Mode", @"title", [NSNumber numberWithInteger:RoyalIconDisplay], @"icon", nil],
                    [NSDictionary dictionaryWithObjectsAndKeys:@"deck", @"key", @"Control Deck", @"title", [NSNumber numberWithInteger:RoyalIconControlDeck], @"icon", nil],
                    [NSDictionary dictionaryWithObjectsAndKeys:@"dashboard", @"key", @"System Dashboard", @"title", [NSNumber numberWithInteger:RoyalIconDashboard], @"icon", nil],
                    nil], @"items",
                nil],
            [NSDictionary dictionaryWithObjectsAndKeys:
                @"DEVELOPMENT", @"section",
                [NSArray arrayWithObjects:
                    [NSDictionary dictionaryWithObjectsAndKeys:@"devhub", @"key", @"Developer Hub", @"title", [NSNumber numberWithInteger:RoyalIconDevHub], @"icon", nil],
                    [NSDictionary dictionaryWithObjectsAndKeys:@"terminal", @"key", @"Terminal", @"title", [NSNumber numberWithInteger:RoyalIconTerminal], @"icon", nil],
                    [NSDictionary dictionaryWithObjectsAndKeys:@"netlab", @"key", @"Network Lab", @"title", [NSNumber numberWithInteger:RoyalIconNetworkLab], @"icon", nil],
                    nil], @"items",
                nil],
            [NSDictionary dictionaryWithObjectsAndKeys:
                @"INPUT & HARDWARE", @"section",
                [NSArray arrayWithObjects:
                    [NSDictionary dictionaryWithObjectsAndKeys:@"trackpad", @"key", @"Trackpad", @"title", [NSNumber numberWithInteger:RoyalIconTrackpad], @"icon", nil],
                    [NSDictionary dictionaryWithObjectsAndKeys:@"camera", @"key", @"Camera", @"title", [NSNumber numberWithInteger:RoyalIconCamera], @"icon", nil],
                    nil], @"items",
                nil],
            [NSDictionary dictionaryWithObjectsAndKeys:
                @"MEDIA", @"section",
                [NSArray arrayWithObjects:
                    [NSDictionary dictionaryWithObjectsAndKeys:@"spotify", @"key", @"Spotify", @"title", [NSNumber numberWithInteger:RoyalIconSpotify], @"icon", nil],
                    nil], @"items",
                nil],
            [NSDictionary dictionaryWithObjectsAndKeys:
                @"UTILITIES", @"section",
                [NSArray arrayWithObjects:
                    [NSDictionary dictionaryWithObjectsAndKeys:@"calculator", @"key", @"Calculator", @"title", [NSNumber numberWithInteger:RoyalIconCalculator], @"icon", nil],
                    [NSDictionary dictionaryWithObjectsAndKeys:@"pomodoro", @"key", @"Pomodoro Timer", @"title", [NSNumber numberWithInteger:RoyalIconPomodoro], @"icon", nil],
                    nil], @"items",
                nil],
            nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    _pairAlert.delegate = nil;
    [_pairAlert release];
    [self detachCurrentChild];
    [_backdrop release];
    [_workspaceContainer release];
    [_portraitTopBar release];
    [_menuBtn release];
    [_portraitTitleLbl release];
    [_portraitSoundBtn release];
    [_contentHostView release];
    [_drawerScrim release];
    [_sidebarView release];
    [_sidebarScroll release];
    [_sidebarHeader release];
    [_sidebarFooter release];
    [_sidebarStatusPill release];
    [_sidebarSoundBtn release];
    [_dock release];
    [_launchOverlay release];
    [_sidebarSections release];
    [_sidebarButtons release];
    [_activeKey release];
    [_suspendedModuleKey release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"LINK by Shuraim";
    self.view.backgroundColor = [RoyalTheme bgIvory];

    _backdrop = [[RoyalBackdropView alloc] initWithFrame:self.view.bounds];
    _backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_backdrop];

    _workspaceContainer = [[UIView alloc] initWithFrame:CGRectZero];
    _workspaceContainer.backgroundColor = [UIColor clearColor];
    [self.view addSubview:_workspaceContainer];

    // Portrait compact top bar (auto-hidden when landscape persistent sidebar is visible)
    _portraitTopBar = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStylePanel];
    ((RoyalGlassView *)_portraitTopBar).cornerRadius = 0.0;
    [_workspaceContainer addSubview:_portraitTopBar];

    _menuBtn = [[RoyalButton buttonWithTitle:@"Modules" icon:RoyalIconMenu style:RoyalButtonStyleChampagne frame:CGRectZero] retain];
    [_menuBtn addTarget:self action:@selector(togglePortraitSidebar) forControlEvents:UIControlEventTouchUpInside];
    [_portraitTopBar addSubview:_menuBtn];

    _portraitTitleLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontSerifDisplay:18] color:[RoyalTheme textPrimary]] retain];
    _portraitTitleLbl.text = @"Overview";
    _portraitTitleLbl.textAlignment = UITextAlignmentCenter;
    [_portraitTopBar addSubview:_portraitTitleLbl];

    _portraitSoundBtn = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    _portraitSoundBtn.layer.cornerRadius = 10.0;
    _portraitSoundBtn.layer.borderWidth = 1.0;
    _portraitSoundBtn.layer.borderColor = [RoyalTheme borderGold].CGColor;
    _portraitSoundBtn.backgroundColor = [RoyalTheme bgGlassElevated];
    [_portraitSoundBtn addTarget:self action:@selector(toggleSound) forControlEvents:UIControlEventTouchUpInside];
    [_portraitTopBar addSubview:_portraitSoundBtn];

    _contentHostView = [[UIView alloc] initWithFrame:CGRectZero];
    _contentHostView.backgroundColor = [UIColor clearColor];
    _contentHostView.clipsToBounds = YES;
    [_workspaceContainer addSubview:_contentHostView];

    // Portrait scrim for closing drawer
    _drawerScrim = [[UIView alloc] initWithFrame:self.view.bounds];
    _drawerScrim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _drawerScrim.backgroundColor = [UIColor colorWithRed:0.102 green:0.086 blue:0.071 alpha:0.34];
    _drawerScrim.alpha = 0.0;
    _drawerScrim.hidden = YES;
    UITapGestureRecognizer *scrimTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closePortraitSidebar)];
    [_drawerScrim addGestureRecognizer:scrimTap];
    [scrimTap release];
    [self.view addSubview:_drawerScrim];

    // Left macOS-style Glass Sidebar
    _sidebarView = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStylePanel];
    _sidebarView.cornerRadius = 0.0;
    [self.view addSubview:_sidebarView];

    [self buildSidebarContents];

    // Floating Champagne Glass Dock
    _dock = [[RoyalDock alloc] initWithFrame:CGRectZero];
    _dock.delegate = self;
    [_workspaceContainer addSubview:_dock];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateStatus) name:IPSHubStatusChangedNotification object:nil];
    [self updateStatus];
    [self updateSoundIcons];

    [self switchToModuleKey:@"overview" animated:NO];
    [self playCinematicLaunchIfNeeded];
}

- (void)buildSidebarContents {
    _sidebarHeader = [[UIView alloc] initWithFrame:CGRectZero];
    _sidebarHeader.backgroundColor = [UIColor clearColor];
    [_sidebarView addSubview:_sidebarHeader];

    UIView *emblemBox = [[UIView alloc] initWithFrame:CGRectMake(18, 16, 40, 40)];
    emblemBox.backgroundColor = [RoyalTheme bgEspresso];
    emblemBox.layer.cornerRadius = 11.0;
    emblemBox.layer.borderWidth = 1.0;
    emblemBox.layer.borderColor = [RoyalTheme borderGoldStrong].CGColor;
    UIImage *mono = [UIImage imageNamed:@"LinkMonogram"];
    if (!mono) {
        NSString *mp = [[NSBundle mainBundle] pathForResource:@"LinkMonogram" ofType:@"png"];
        if (mp) mono = [UIImage imageWithContentsOfFile:mp];
    }
    UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(6, 6, 28, 28)];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.image = mono ? mono : [RoyalIcon icon:RoyalIconLinkMonogram size:24.0 color:[RoyalTheme accentChampagne]];
    [emblemBox addSubview:iv];
    [iv release];
    [_sidebarHeader addSubview:emblemBox];
    [emblemBox release];

    UILabel *brandTitle = [RoyalTheme labelWithFrame:CGRectMake(68, 14, 150, 24)
                                                font:[RoyalTheme fontSerifDisplay:21]
                                               color:[RoyalTheme textPrimary]];
    brandTitle.text = @"LINK";
    [_sidebarHeader addSubview:brandTitle];

    UILabel *brandSub = [RoyalTheme labelWithFrame:CGRectMake(68, 37, 150, 16)
                                              font:[RoyalTheme fontUISemibold:10.5]
                                             color:[RoyalTheme accentGoldDeep]];
    brandSub.text = @"by Shuraim";
    [_sidebarHeader addSubview:brandSub];

    UIView *hdrRule = [[UIView alloc] initWithFrame:CGRectMake(16, 67, 210, 1)];
    hdrRule.tag = 901;
    hdrRule.backgroundColor = [RoyalTheme borderGold];
    [_sidebarHeader addSubview:hdrRule];
    [hdrRule release];

    _sidebarScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _sidebarScroll.showsVerticalScrollIndicator = NO;
    _sidebarScroll.alwaysBounceVertical = YES;
    [_sidebarView addSubview:_sidebarScroll];

    CGFloat y = 10.0;
    for (NSDictionary *sec in _sidebarSections) {
        UILabel *secLbl = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(18, y, 200, 14) text:[sec objectForKey:@"section"]];
        [_sidebarScroll addSubview:secLbl];
        y += 18.0;

        NSArray *items = [sec objectForKey:@"items"];
        for (NSDictionary *it in items) {
            NSString *key = [it objectForKey:@"key"];
            NSString *title = [it objectForKey:@"title"];
            RoyalIconType iconType = (RoyalIconType)[[it objectForKey:@"icon"] integerValue];

            UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
            row.frame = CGRectMake(10, y, 224, 38);
            row.layer.cornerRadius = 10.0;
            row.accessibilityHint = key;
            [row addTarget:self action:@selector(sidebarItemTapped:) forControlEvents:UIControlEventTouchUpInside];

            UIView *accentBar = [[UIView alloc] initWithFrame:CGRectMake(4, 9, 3, 20)];
            accentBar.tag = 401;
            accentBar.layer.cornerRadius = 1.5;
            accentBar.backgroundColor = [RoyalTheme accentGold];
            accentBar.hidden = YES;
            accentBar.userInteractionEnabled = NO;
            [row addSubview:accentBar];
            [accentBar release];

            UIImageView *riv = [[UIImageView alloc] initWithFrame:CGRectMake(14, 10, 18, 18)];
            riv.tag = 402;
            riv.contentMode = UIViewContentModeScaleAspectFit;
            riv.userInteractionEnabled = NO;
            riv.image = [RoyalIcon icon:iconType size:18.0 color:[RoyalTheme textSecondary]];
            [row addSubview:riv];
            [riv release];

            UILabel *rlbl = [RoyalTheme labelWithFrame:CGRectMake(40, 0, 174, 38)
                                                  font:[RoyalTheme fontUIRegular:13.5]
                                                 color:[RoyalTheme textPrimary]];
            rlbl.tag = 403;
            rlbl.text = title;
            rlbl.userInteractionEnabled = NO;
            [row addSubview:rlbl];

            // Tag stores iconType so we can recolor cleanly
            row.tag = (NSInteger)iconType;

            [_sidebarScroll addSubview:row];
            [_sidebarButtons setObject:row forKey:key];
            y += 40.0;
        }
        y += 8.0;
    }
    _sidebarScroll.contentSize = CGSizeMake(240, y + 10.0);

    _sidebarFooter = [[UIView alloc] initWithFrame:CGRectZero];
    _sidebarFooter.backgroundColor = [UIColor clearColor];
    [_sidebarView addSubview:_sidebarFooter];

    UIView *ftrRule = [[UIView alloc] initWithFrame:CGRectMake(16, 0, 210, 1)];
    ftrRule.tag = 902;
    ftrRule.backgroundColor = [RoyalTheme borderGold];
    [_sidebarFooter addSubview:ftrRule];
    [ftrRule release];

    _sidebarStatusPill = [[RoyalStatusPill alloc] initWithFrame:CGRectMake(14, 12, 172, 32)];
    UITapGestureRecognizer *pillTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(statusPillTapped)];
    [_sidebarStatusPill addGestureRecognizer:pillTap];
    [pillTap release];
    [_sidebarFooter addSubview:_sidebarStatusPill];

    _sidebarSoundBtn = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    _sidebarSoundBtn.frame = CGRectMake(194, 12, 36, 32);
    _sidebarSoundBtn.layer.cornerRadius = 10.0;
    _sidebarSoundBtn.layer.borderWidth = 1.0;
    _sidebarSoundBtn.layer.borderColor = [RoyalTheme borderGold].CGColor;
    _sidebarSoundBtn.backgroundColor = [RoyalTheme bgGlassElevated];
    [_sidebarSoundBtn addTarget:self action:@selector(toggleSound) forControlEvents:UIControlEventTouchUpInside];
    [_sidebarFooter addSubview:_sidebarSoundBtn];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.navigationController) {
        [self.navigationController setNavigationBarHidden:YES animated:animated];
    }
    if (_inDisplayPerformanceMode) {
        [self exitDisplayPerformanceMode];
    }
    [self updateStatus];
    if (_currentVC) {
        [_currentVC viewWillAppear:animated];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (_currentVC) {
        [_currentVC viewWillDisappear:animated];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    if (b.size.width <= 0 || b.size.height <= 0) return;

    [_backdrop updateForBounds:b];

    BOOL landscape = (b.size.width > b.size.height && b.size.width >= 820.0);
    CGFloat sidebarW = landscape ? 248.0 : 264.0;

    if (landscape) {
        _portraitSidebarOpen = NO;
        _drawerScrim.hidden = YES;
        _drawerScrim.alpha = 0.0;
        _portraitTopBar.hidden = YES;

        _sidebarView.frame = CGRectMake(0, 0, sidebarW, b.size.height);
        _workspaceContainer.frame = CGRectMake(sidebarW, 0, b.size.width - sidebarW, b.size.height);
        _contentHostView.frame = _workspaceContainer.bounds;
    } else {
        _portraitTopBar.hidden = NO;
        _workspaceContainer.frame = b;
        _portraitTopBar.frame = CGRectMake(0, 0, b.size.width, 54.0);
        _menuBtn.frame = CGRectMake(14, 9, 108, 36);
        _portraitTitleLbl.frame = CGRectMake(132, 9, MAX(120, b.size.width - 264), 36);
        _portraitSoundBtn.frame = CGRectMake(b.size.width - 52, 9, 38, 36);
        _contentHostView.frame = CGRectMake(0, 54.0, b.size.width, b.size.height - 54.0);

        CGFloat sx = _portraitSidebarOpen ? 0.0 : -sidebarW - 12.0;
        _sidebarView.frame = CGRectMake(sx, 0, sidebarW, b.size.height);
        _drawerScrim.hidden = !_portraitSidebarOpen;
        _drawerScrim.alpha = _portraitSidebarOpen ? 1.0 : 0.0;
    }

    // Sidebar internal layout
    _sidebarHeader.frame = CGRectMake(0, 0, sidebarW, 68.0);
    [_sidebarHeader viewWithTag:901].frame = CGRectMake(16, 67, sidebarW - 32, 1);

    CGFloat footerH = 58.0;
    _sidebarFooter.frame = CGRectMake(0, b.size.height - footerH, sidebarW, footerH);
    [_sidebarFooter viewWithTag:902].frame = CGRectMake(16, 0, sidebarW - 32, 1);
    _sidebarStatusPill.frame = CGRectMake(14, 13, sidebarW - 72, 32);
    _sidebarSoundBtn.frame = CGRectMake(sidebarW - 50, 13, 36, 32);

    _sidebarScroll.frame = CGRectMake(0, 68.0, sidebarW, b.size.height - 68.0 - footerH);
    for (UIButton *row in [_sidebarButtons allValues]) {
        CGRect rf = row.frame;
        row.frame = CGRectMake(10, rf.origin.y, sidebarW - 20, rf.size.height);
        [row viewWithTag:403].frame = CGRectMake(40, 0, sidebarW - 68, 38);
    }

    // Dock position inside workspaceContainer
    CGSize dockSz = [_dock preferredSizeForContainerWidth:_workspaceContainer.bounds.size.width];
    BOOL hideDock = [self shouldHideDockForKey:_activeKey];
    CGFloat dockY = hideDock
        ? _workspaceContainer.bounds.size.height + 24.0
        : _workspaceContainer.bounds.size.height - dockSz.height - 14.0;
    _dock.frame = CGRectMake(floor((_workspaceContainer.bounds.size.width - dockSz.width) * 0.5),
                             dockY, dockSz.width, dockSz.height);
    _dock.alpha = hideDock ? 0.0 : 1.0;

    if (_currentVC) {
        _currentVC.view.frame = _contentHostView.bounds;
    }
    if (_launchOverlay) {
        _launchOverlay.frame = b;
    }
}

- (BOOL)shouldHideDockForKey:(NSString *)key {
    return ([key isEqualToString:@"trackpad"] || [key isEqualToString:@"camera"]);
}

- (void)togglePortraitSidebar {
    _portraitSidebarOpen = !_portraitSidebarOpen;
    if (_portraitSidebarOpen) _drawerScrim.hidden = NO;
    [UIView animateWithDuration:[RoyalTheme duration:0.24] delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        [self viewDidLayoutSubviews];
    } completion:^(BOOL finished) {
        (void)finished;
        if (!_portraitSidebarOpen) _drawerScrim.hidden = YES;
    }];
}

- (void)closePortraitSidebar {
    if (!_portraitSidebarOpen) return;
    _portraitSidebarOpen = NO;
    [UIView animateWithDuration:[RoyalTheme duration:0.20] delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        [self viewDidLayoutSubviews];
    } completion:^(BOOL finished) {
        (void)finished;
        _drawerScrim.hidden = YES;
    }];
}

- (void)updateStatus {
    IPSHubClient *hub = [IPSHubClient shared];
    if (hub.usbConnected) {
        [_sidebarStatusPill setStatusText:[NSString stringWithFormat:@"USB · %@", hub.hostName ?: @"MacBook"]
                                  color:[RoyalTheme statusConnected]
                                 online:YES];
    } else if (hub.wifiHost.length > 0 && hub.deviceKeyHex.length == 64) {
        [_sidebarStatusPill setStatusText:[NSString stringWithFormat:@"Wi-Fi · %@", hub.wifiHost]
                                  color:[RoyalTheme accentGoldDeep]
                                 online:YES];
    } else if (hub.wifiHost.length > 0) {
        [_sidebarStatusPill setStatusText:@"Wi-Fi (Tap to Pair)"
                                  color:[RoyalTheme statusWarning]
                                 online:NO];
    } else {
        [_sidebarStatusPill setStatusText:@"Offline (iPad)"
                                  color:[RoyalTheme statusNeutral]
                                 online:NO];
    }
}

- (void)updateSoundIcons {
    BOOL on = [RoyalSoundFeedback isEnabled];
    RoyalIconType ic = on ? RoyalIconSoundOn : RoyalIconSoundOff;
    UIColor *col = on ? [RoyalTheme accentGoldDeep] : [RoyalTheme textTertiary];
    UIImage *img = [RoyalIcon icon:ic size:18.0 color:col];
    [_sidebarSoundBtn setImage:img forState:UIControlStateNormal];
    [_portraitSoundBtn setImage:img forState:UIControlStateNormal];
}

- (void)toggleSound {
    BOOL next = ![RoyalSoundFeedback isEnabled];
    [RoyalSoundFeedback setEnabled:next];
    [self updateSoundIcons];
    if (next) [RoyalSoundFeedback playConfirm];
}

- (void)sidebarItemTapped:(UIButton *)sender {
    [RoyalSoundFeedback playTap];
    NSString *key = sender.accessibilityHint;
    [self closePortraitSidebar];
    if (!key) return;
    if ([key isEqualToString:@"display"]) {
        [self showDisplayPopup];
        return;
    }
    [self switchToModuleKey:key animated:YES];
}

#pragma mark - RoyalDockDelegate

- (void)royalDock:(RoyalDock *)dock didSelectKey:(NSString *)key {
    (void)dock;
    if ([key isEqualToString:@"display"]) {
        [self showDisplayPopup];
        return;
    }
    [self switchToModuleKey:key animated:YES];
}

#pragma mark - IPSOverviewDelegate

- (void)overviewRequestDisplayPopup {
    [self showDisplayPopup];
}

- (void)overviewSelectModuleKey:(NSString *)key {
    [self switchToModuleKey:key animated:YES];
}

- (void)overviewRequestPairingPrompt {
    [self statusPillTapped];
}

- (void)statusPillTapped {
    IPSHubClient *hub = [IPSHubClient shared];
    if (hub.deviceKeyHex.length == 64 && hub.usbConnected) {
        [self switchToModuleKey:@"overview" animated:YES];
        return;
    }
    _pairAlert.delegate = nil;
    [_pairAlert release];
    _pairAlert = [[UIAlertView alloc] initWithTitle:@"Pair MacBook Hub"
                                            message:@"Enter the 6-digit pairing PIN from `ipad pin` or host logs:"
                                           delegate:self
                                  cancelButtonTitle:@"Cancel"
                                  otherButtonTitles:@"Pair", nil];
    _pairAlert.alertViewStyle = UIAlertViewStylePlainTextInput;
    UITextField *tf = [_pairAlert textFieldAtIndex:0];
    tf.keyboardType = UIKeyboardTypeNumberPad;
    tf.placeholder = @"6-digit PIN";
    [_pairAlert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == alertView.cancelButtonIndex) return;
    NSString *pin = [[alertView textFieldAtIndex:0].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (pin.length == 0) return;
    [[IPSHubClient shared] pairWithPin:pin completion:^(BOOL ok, NSString *errorMsg) {
        [self updateStatus];
        if (!ok) {
            UIAlertView *err = [[[UIAlertView alloc] initWithTitle:@"Pairing Failed"
                                                           message:errorMsg ?: @"Check PIN and host connection."
                                                          delegate:nil
                                                 cancelButtonTitle:@"OK"
                                                 otherButtonTitles:nil] autorelease];
            [err show];
        } else {
            [RoyalSoundFeedback playConfirm];
        }
    }];
}

#pragma mark - Display Mode Popup

- (void)showDisplayPopup {
    if (_displayPopup) return;
    _displayPopup = [RoyalDisplayPopup showInView:self.view delegate:self];
}

- (void)displayPopup:(RoyalDisplayPopup *)popup didSelectMode:(NSString *)mode {
    (void)popup;
    _displayPopup = nil;
    if (!mode) return;
    [self enterDisplayPerformanceMode];
    IPSViewController *vc = [[[IPSViewController alloc] initWithPort:_wifiPort usbPort:_usbPort displayMode:mode] autorelease];
    if (self.navigationController) {
        [self.navigationController pushViewController:vc animated:YES];
    }
}

- (void)enterDisplayPerformanceMode {
    if (_inDisplayPerformanceMode) return;
    _inDisplayPerformanceMode = YES;
    [_suspendedModuleKey release];
    _suspendedModuleKey = [_activeKey copy];

    // Tear down active child VC timers/polling cleanly and release Royal Glass textures during streaming
    [self detachCurrentChild];
    [self dismissLaunchOverlay];
    [self.view.layer removeAllAnimations];
    [_backdrop releaseTexture];
    _sidebarView.hidden = YES;
    _workspaceContainer.hidden = YES;
    _dock.hidden = YES;
    _drawerScrim.hidden = YES;
}

- (void)exitDisplayPerformanceMode {
    if (!_inDisplayPerformanceMode) return;
    _inDisplayPerformanceMode = NO;

    _sidebarView.hidden = NO;
    _workspaceContainer.hidden = NO;
    _dock.hidden = NO;
    [_backdrop updateForBounds:self.view.bounds];

    NSString *restoreKey = _suspendedModuleKey ? [[_suspendedModuleKey copy] autorelease] : @"overview";
    [_suspendedModuleKey release];
    _suspendedModuleKey = nil;
    [self switchToModuleKey:restoreKey animated:NO];
    [self.view setNeedsLayout];
}

- (void)displayPopupDidCancel:(RoyalDisplayPopup *)popup {
    (void)popup;
    _displayPopup = nil;
}

#pragma mark - Module Containment Switching

- (void)detachCurrentChild {
    if (!_currentVC) return;
    [_currentVC willMoveToParentViewController:nil];
    [_currentVC.view willMoveToSuperview:nil];
    [_currentVC viewWillDisappear:NO];
    [_currentVC.view removeFromSuperview];
    [_currentVC viewDidDisappear:NO];
    [_currentVC removeFromParentViewController];
    [_currentVC release];
    _currentVC = nil;
}

- (UIViewController *)createViewControllerForKey:(NSString *)key titleOut:(NSString **)titleOut {
    NSString *title = @"Overview";
    UIViewController *vc = nil;
    if ([key isEqualToString:@"overview"]) {
        IPSOverviewVC *ov = [[IPSOverviewVC alloc] init];
        ov.overviewDelegate = self;
        vc = ov;
        title = @"Overview";
    } else if ([key isEqualToString:@"deck"]) {
        vc = [[IPSControlDeckVC alloc] init];
        title = @"Control Deck";
    } else if ([key isEqualToString:@"dashboard"]) {
        vc = [[IPSSystemDashboardVC alloc] init];
        title = @"System Dashboard";
    } else if ([key isEqualToString:@"devhub"]) {
        vc = [[IPSDevHubVC alloc] init];
        title = @"Developer Hub";
    } else if ([key isEqualToString:@"terminal"]) {
        vc = [[IPSTerminalVC alloc] init];
        title = @"Terminal";
    } else if ([key isEqualToString:@"netlab"]) {
        vc = [[IPSNetLabVC alloc] init];
        title = @"Network Lab";
    } else if ([key isEqualToString:@"trackpad"]) {
        vc = [[IPSInputVC alloc] init];
        title = @"Trackpad";
    } else if ([key isEqualToString:@"camera"]) {
        vc = [[IPSCameraVC alloc] init];
        title = @"Camera";
    } else if ([key isEqualToString:@"calculator"]) {
        vc = [[IPSCalculatorVC alloc] init];
        title = @"Calculator";
    } else if ([key isEqualToString:@"pomodoro"]) {
        vc = [[IPSPomodoroVC alloc] init];
        title = @"Pomodoro Timer";
    } else if ([key isEqualToString:@"spotify"]) {
        vc = [[IPSSpotifyVC alloc] init];
        title = @"Spotify";
    }
    if (titleOut) *titleOut = title;
    return [vc autorelease];
}

- (void)switchToModuleKey:(NSString *)key animated:(BOOL)animated {
    if (!key) key = @"overview";
    if (_currentVC && [_activeKey isEqualToString:key]) return;

    NSString *modTitle = @"Overview";
    UIViewController *nextVC = [self createViewControllerForKey:key titleOut:&modTitle];
    if (!nextVC) return;

    [_activeKey release];
    _activeKey = [key copy];
    _portraitTitleLbl.text = modTitle;

    // Update sidebar active highlight
    for (NSString *k in _sidebarButtons) {
        UIButton *row = [_sidebarButtons objectForKey:k];
        BOOL active = [k isEqualToString:_activeKey];
        UIView *bar = [row viewWithTag:401];
        UIImageView *iv = (UIImageView *)[row viewWithTag:402];
        UILabel *lbl = (UILabel *)[row viewWithTag:403];
        RoyalIconType iconType = (RoyalIconType)row.tag;
        bar.hidden = !active;
        row.backgroundColor = active ? [RoyalTheme bgChampagne] : [UIColor clearColor];
        iv.image = [RoyalIcon icon:iconType size:18.0 color:(active ? [RoyalTheme accentGoldDeep] : [RoyalTheme textSecondary])];
        lbl.font = active ? [RoyalTheme fontUISemibold:13.5] : [RoyalTheme fontUIRegular:13.5];
        lbl.textColor = active ? [RoyalTheme textPrimary] : [RoyalTheme textSecondary];
    }

    [_dock setActiveKey:_activeKey];

    // Update Dock visibility cleanly
    BOOL hideDock = [self shouldHideDockForKey:_activeKey];
    CGSize dockSz = [_dock preferredSizeForContainerWidth:_workspaceContainer.bounds.size.width];
    CGFloat dockY = hideDock
        ? _workspaceContainer.bounds.size.height + 24.0
        : _workspaceContainer.bounds.size.height - dockSz.height - 14.0;
    [UIView animateWithDuration:(animated ? [RoyalTheme duration:0.22] : 0.0) animations:^{
        _dock.frame = CGRectMake(floor((_workspaceContainer.bounds.size.width - dockSz.width) * 0.5),
                                 dockY, dockSz.width, dockSz.height);
        _dock.alpha = hideDock ? 0.0 : 1.0;
    }];

    // Cleanly detach old VC and mount new VC
    [self detachCurrentChild];

    _currentVC = [nextVC retain];
    [self addChildViewController:_currentVC];
    _currentVC.view.frame = _contentHostView.bounds;
    _currentVC.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if (animated && [RoyalTheme duration:0.18] > 0.0) {
        _currentVC.view.alpha = 0.0;
        [_contentHostView addSubview:_currentVC.view];
        [_currentVC didMoveToParentViewController:self];
        [UIView animateWithDuration:[RoyalTheme duration:0.18] animations:^{
            _currentVC.view.alpha = 1.0;
        }];
    } else {
        [_contentHostView addSubview:_currentVC.view];
        [_currentVC didMoveToParentViewController:self];
    }
}

#pragma mark - Cinematic Core Animation Launch Sequence

- (void)playCinematicLaunchIfNeeded {
    if (_didPlayLaunch) return;
    _didPlayLaunch = YES;

    BOOL reduce = [RoyalTheme reduceMotionEnabled];
    if (reduce) return;

    CGRect b = self.view.bounds;
    _launchOverlay = [[UIView alloc] initWithFrame:b];
    _launchOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _launchOverlay.backgroundColor = [RoyalTheme bgIvory];

    UITapGestureRecognizer *skipTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissLaunchOverlay)];
    [_launchOverlay addGestureRecognizer:skipTap];
    [skipTap release];

    UIView *centerHolder = [[UIView alloc] initWithFrame:CGRectMake(floor((b.size.width - 280) * 0.5),
                                                                    floor((b.size.height - 230) * 0.5),
                                                                    280, 230)];
    centerHolder.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                                    UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    centerHolder.tag = 950;
    [_launchOverlay addSubview:centerHolder];
    [centerHolder release];

    // Concentric antique-gold orbit stroke
    CAShapeLayer *orbit = [CAShapeLayer layer];
    UIBezierPath *circlePath = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(82, 8, 116, 116)];
    orbit.path = circlePath.CGPath;
    orbit.fillColor = [UIColor clearColor].CGColor;
    orbit.strokeColor = [RoyalTheme borderGoldStrong].CGColor;
    orbit.lineWidth = 1.25;
    orbit.strokeEnd = 0.0;
    [centerHolder.layer addSublayer:orbit];

    UIView *emblemTile = [[UIView alloc] initWithFrame:CGRectMake(96, 22, 88, 88)];
    emblemTile.backgroundColor = [RoyalTheme bgEspresso];
    emblemTile.layer.cornerRadius = 22.0;
    emblemTile.layer.borderWidth = 1.5;
    emblemTile.layer.borderColor = [RoyalTheme accentGold].CGColor;
    emblemTile.alpha = 0.0;
    emblemTile.transform = CGAffineTransformMakeScale(0.88, 0.88);
    UIImage *mono = [UIImage imageNamed:@"LinkMonogram"];
    if (!mono) {
        NSString *mp = [[NSBundle mainBundle] pathForResource:@"LinkMonogram" ofType:@"png"];
        if (mp) mono = [UIImage imageWithContentsOfFile:mp];
    }
    UIImageView *eiv = [[UIImageView alloc] initWithFrame:CGRectMake(14, 14, 60, 60)];
    eiv.contentMode = UIViewContentModeScaleAspectFit;
    eiv.image = mono ? mono : [RoyalIcon icon:RoyalIconLinkMonogram size:52.0 color:[RoyalTheme accentChampagne]];
    [emblemTile addSubview:eiv];
    [eiv release];
    [centerHolder addSubview:emblemTile];
    [emblemTile release];

    UILabel *wordmark = [RoyalTheme labelWithFrame:CGRectMake(0, 134, 280, 44)
                                              font:[RoyalTheme fontSerifDisplay:40]
                                             color:[RoyalTheme textPrimary]];
    wordmark.text = @"LINK";
    wordmark.textAlignment = UITextAlignmentCenter;
    wordmark.alpha = 0.0;
    wordmark.transform = CGAffineTransformMakeTranslation(0, 10);
    [centerHolder addSubview:wordmark];

    UILabel *byLbl = [RoyalTheme labelWithFrame:CGRectMake(0, 174, 280, 24)
                                           font:[RoyalTheme fontSerifTitle:18]
                                          color:[RoyalTheme accentGoldDeep]];
    byLbl.text = @"by Shuraim";
    byLbl.textAlignment = UITextAlignmentCenter;
    byLbl.alpha = 0.0;
    byLbl.transform = CGAffineTransformMakeTranslation(0, 10);
    [centerHolder addSubview:byLbl];

    UILabel *edLbl = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(0, 204, 280, 14) text:@"ROYAL GLASS EDITION"];
    edLbl.textAlignment = UITextAlignmentCenter;
    edLbl.alpha = 0.0;
    [centerHolder addSubview:edLbl];

    [self.view addSubview:_launchOverlay];

    // 1. Stroke orbit & reveal emblem (0-420ms)
    CABasicAnimation *draw = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
    draw.fromValue = [NSNumber numberWithFloat:0.0];
    draw.toValue = [NSNumber numberWithFloat:1.0];
    draw.duration = 0.45;
    draw.fillMode = kCAFillModeForwards;
    draw.removedOnCompletion = NO;
    [orbit addAnimation:draw forKey:@"orbitReveal"];

    [UIView animateWithDuration:0.38 delay:0.04 options:UIViewAnimationOptionCurveEaseOut animations:^{
        emblemTile.alpha = 1.0;
        emblemTile.transform = CGAffineTransformIdentity;
    } completion:nil];

    // 2. Wordmark + signature reveal (260-760ms)
    [UIView animateWithDuration:0.42 delay:0.26 options:UIViewAnimationOptionCurveEaseOut animations:^{
        wordmark.alpha = 1.0;
        wordmark.transform = CGAffineTransformIdentity;
        byLbl.alpha = 1.0;
        byLbl.transform = CGAffineTransformIdentity;
    } completion:nil];

    [UIView animateWithDuration:0.32 delay:0.45 options:UIViewAnimationOptionCurveEaseOut animations:^{
        edLbl.alpha = 1.0;
    } completion:nil];

    // 3. Reveal workspace cleanly (980-1320ms)
    [self performSelector:@selector(dismissLaunchOverlay) withObject:nil afterDelay:1.02];
}

- (void)dismissLaunchOverlay {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dismissLaunchOverlay) object:nil];
    if (!_launchOverlay) return;
    UIView *ov = _launchOverlay;
    _launchOverlay = nil;
    [UIView animateWithDuration:0.32 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
        ov.alpha = 0.0;
    } completion:^(BOOL finished) {
        (void)finished;
        [ov removeFromSuperview];
        [ov release];
    }];
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)o {
    (void)o;
    return YES;
}

- (NSUInteger)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}

@end
