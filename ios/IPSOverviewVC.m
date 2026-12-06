#import "IPSOverviewVC.h"
#import "RoyalTheme.h"
#import "RoyalIcon.h"
#import "IPSHubClient.h"
#import <sys/utsname.h>

static NSDictionary *OVDict(id obj) { return [obj isKindOfClass:[NSDictionary class]] ? (NSDictionary *)obj : nil; }
static NSNumber *OVNum(id obj) { return [obj isKindOfClass:[NSNumber class]] ? (NSNumber *)obj : nil; }

@implementation IPSOverviewVC {
    UIScrollView *_scroll;
    RoyalGlassView *_heroCard;
    UILabel *_eyebrowLbl;
    UILabel *_titleLbl;
    UILabel *_subtitleLbl;
    RoyalStatusPill *_connPill;
    RoyalButton *_pairBtn;

    RoyalGlassView *_displayCard;
    RoyalButton *_displayBtn;

    RoyalGlassView *_telemetryCard;
    UILabel *_cpuValLbl;
    UILabel *_ramValLbl;
    UILabel *_tempValLbl;
    UILabel *_netValLbl;
    UILabel *_telemetryNoteLbl;

    RoyalGlassView *_quickSectionCard;
    NSMutableArray *_quickCards;
    NSTimer *_pollTimer;
    BOOL _visible;
}
@synthesize overviewDelegate = _overviewDelegate;

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_pollTimer invalidate]; _pollTimer = nil;
    [_scroll release];
    [_heroCard release];
    [_eyebrowLbl release];
    [_titleLbl release];
    [_subtitleLbl release];
    [_connPill release];
    [_pairBtn release];
    [_displayCard release];
    [_displayBtn release];
    [_telemetryCard release];
    [_cpuValLbl release];
    [_ramValLbl release];
    [_tempValLbl release];
    [_netValLbl release];
    [_telemetryNoteLbl release];
    [_quickSectionCard release];
    [_quickCards release];
    [super dealloc];
}

- (NSString *)hardwareModelId {
    struct utsname u;
    if (uname(&u) == 0) {
        return [NSString stringWithUTF8String:u.machine];
    }
    return @"iPad";
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];

    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.alwaysBounceVertical = YES;
    _scroll.showsVerticalScrollIndicator = YES;
    [self.view addSubview:_scroll];

    // 1. Editorial Workspace Hero Header
    _heroCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    [_scroll addSubview:_heroCard];

    _eyebrowLbl = [[RoyalTheme eyebrowLabelWithFrame:CGRectZero text:@"ROYAL GLASS EDITION · TWO-DEVICE WORKSPACE · V0.5.1"] retain];
    [_heroCard addSubview:_eyebrowLbl];

    _titleLbl = [[RoyalTheme labelWithFrame:CGRectZero
                                       font:[RoyalTheme fontSerifDisplay:30]
                                      color:[RoyalTheme textPrimary]] retain];
    _titleLbl.text = @"LINK by Shuraim";
    [_heroCard addSubview:_titleLbl];

    UIDevice *dev = [UIDevice currentDevice];
    dev.batteryMonitoringEnabled = YES;
    int bat = (int)(dev.batteryLevel * 100.0);
    _subtitleLbl = [[RoyalTheme labelWithFrame:CGRectZero
                                          font:[RoyalTheme fontUIRegular:13]
                                         color:[RoyalTheme textSecondary]] retain];
    _subtitleLbl.text = [NSString stringWithFormat:@"%@ (%@) · iOS %@ · Battery %@%% · Ready",
                         dev.name ?: @"iPad",
                         [self hardwareModelId],
                         dev.systemVersion ?: @"10.3.4",
                         (bat >= 0) ? [NSString stringWithFormat:@"%d", bat] : @"N/A"];
    _subtitleLbl.adjustsFontSizeToFitWidth = YES;
    _subtitleLbl.minimumScaleFactor = 0.78;
    [_heroCard addSubview:_subtitleLbl];

    _connPill = [[RoyalStatusPill alloc] initWithFrame:CGRectMake(0, 0, 176, 30)];
    [_heroCard addSubview:_connPill];

    _pairBtn = [[RoyalButton buttonWithTitle:@"Pair Host PIN" style:RoyalButtonStyleChampagne frame:CGRectZero] retain];
    [_pairBtn addTarget:self action:@selector(pairTapped) forControlEvents:UIControlEventTouchUpInside];
    [_heroCard addSubview:_pairBtn];

    // 2. Primary Display Mode Card
    _displayCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleElevated];
    [_scroll addSubview:_displayCard];

    UIView *dspIconBox = [[UIView alloc] initWithFrame:CGRectMake(22, 22, 54, 54)];
    dspIconBox.tag = 501;
    dspIconBox.backgroundColor = [RoyalTheme bgEspresso];
    dspIconBox.layer.cornerRadius = 14.0;
    dspIconBox.layer.borderWidth = 1.0;
    dspIconBox.layer.borderColor = [RoyalTheme borderGoldStrong].CGColor;
    UIImageView *dspIv = [RoyalIcon iconView:RoyalIconDisplay size:28.0 color:[RoyalTheme accentChampagne]];
    dspIv.frame = CGRectMake(13, 13, 28, 28);
    [dspIconBox addSubview:dspIv];
    [_displayCard addSubview:dspIconBox];
    [dspIconBox release];

    UILabel *dspEyebrow = [RoyalTheme eyebrowLabelWithFrame:CGRectZero text:@"CORE WORKSPACE BRIDGE"];
    dspEyebrow.tag = 502;
    [_displayCard addSubview:dspEyebrow];

    UILabel *dspTitle = [RoyalTheme labelWithFrame:CGRectZero
                                              font:[RoyalTheme fontSerifDisplay:22]
                                             color:[RoyalTheme textPrimary]];
    dspTitle.tag = 503;
    dspTitle.text = @"Display Mode";
    [_displayCard addSubview:dspTitle];

    UILabel *dspDesc = [RoyalTheme labelWithFrame:CGRectZero
                                             font:[RoyalTheme fontUIRegular:13]
                                            color:[RoyalTheme textSecondary]];
    dspDesc.tag = 504;
    dspDesc.numberOfLines = 2;
    dspDesc.text = @"Extend your GNOME Wayland desktop or mirror your primary screen with full multitouch support.";
    [_displayCard addSubview:dspDesc];

    _displayBtn = [[RoyalButton buttonWithTitle:@"Open Display Mode"
                                           icon:RoyalIconDisplay
                                          style:RoyalButtonStylePrimaryGold
                                          frame:CGRectZero] retain];
    [_displayBtn addTarget:self action:@selector(displayTapped) forControlEvents:UIControlEventTouchUpInside];
    [_displayCard addSubview:_displayBtn];

    // 3. Live MacBook Hardware Telemetry Snippet
    _telemetryCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    [_scroll addSubview:_telemetryCard];

    UILabel *telEyebrow = [RoyalTheme eyebrowLabelWithFrame:CGRectZero text:@"HOST TELEMETRY SNAPSHOT"];
    telEyebrow.tag = 601;
    [_telemetryCard addSubview:telEyebrow];

    _telemetryNoteLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontUIRegular:12] color:[RoyalTheme textTertiary]] retain];
    _telemetryNoteLbl.text = @"Connect MacBook via USB or Wi-Fi to inspect live sensors.";
    [_telemetryCard addSubview:_telemetryNoteLbl];

    _cpuValLbl = [[self addTelemetryCellIn:_telemetryCard title:@"CPU LOAD" tagBase:610] retain];
    _ramValLbl = [[self addTelemetryCellIn:_telemetryCard title:@"MEMORY" tagBase:620] retain];
    _tempValLbl = [[self addTelemetryCellIn:_telemetryCard title:@"PACKAGE TEMP" tagBase:630] retain];
    _netValLbl = [[self addTelemetryCellIn:_telemetryCard title:@"LINK RTT" tagBase:640] retain];

    // 4. Curated Quick Launch Cards (Modules + Standalone Offline)
    _quickSectionCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStylePanel];
    [_scroll addSubview:_quickSectionCard];

    UILabel *qEyebrow = [RoyalTheme eyebrowLabelWithFrame:CGRectZero text:@"MODULES & STANDALONE UTILITIES"];
    qEyebrow.tag = 701;
    [_quickSectionCard addSubview:qEyebrow];

    NSArray *quickDefs = [NSArray arrayWithObjects:
        [NSDictionary dictionaryWithObjectsAndKeys:@"deck", @"key", @"Control Deck", @"title", @"Apps, scripts, media & power", @"sub", [NSNumber numberWithInteger:RoyalIconControlDeck], @"icon", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:@"dashboard", @"key", @"System Dashboard", @"title", @"Live MacBook monitor", @"sub", [NSNumber numberWithInteger:RoyalIconDashboard], @"icon", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:@"terminal", @"key", @"Terminal", @"title", @"Authenticated host shell", @"sub", [NSNumber numberWithInteger:RoyalIconTerminal], @"icon", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:@"devhub", @"key", @"Developer Hub", @"title", @"Git repos, runner & logs", @"sub", [NSNumber numberWithInteger:RoyalIconDevHub], @"icon", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:@"spotify", @"key", @"Spotify", @"title", @"MacBook playback & artwork", @"sub", [NSNumber numberWithInteger:RoyalIconSpotify], @"icon", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:@"calculator", @"key", @"Calculator", @"title", @"Offline programmer math", @"sub", [NSNumber numberWithInteger:RoyalIconCalculator], @"icon", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:@"pomodoro", @"key", @"Pomodoro Timer", @"title", @"Offline focus cadence", @"sub", [NSNumber numberWithInteger:RoyalIconPomodoro], @"icon", nil],
        nil];

    _quickCards = [[NSMutableArray alloc] initWithCapacity:quickDefs.count];
    for (NSUInteger i = 0; i < quickDefs.count; i++) {
        NSDictionary *d = [quickDefs objectAtIndex:i];
        UIButton *btn = [self buildQuickTileWithDef:d index:i];
        [_quickSectionCard addSubview:btn];
        [_quickCards addObject:btn];
    }

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateStatus) name:IPSHubStatusChangedNotification object:nil];
    [self updateStatus];
}

- (UILabel *)addTelemetryCellIn:(UIView *)parent title:(NSString *)title tagBase:(NSInteger)tagBase {
    UIView *box = [[UIView alloc] initWithFrame:CGRectZero];
    box.tag = tagBase;
    box.backgroundColor = [UIColor colorWithRed:0.961 green:0.937 blue:0.898 alpha:0.65];
    box.layer.cornerRadius = 11.0;
    box.layer.borderWidth = 1.0;
    box.layer.borderColor = [RoyalTheme borderSubtle].CGColor;
    [parent addSubview:box];
    [box release];

    UILabel *t = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(12, 8, 120, 12) text:title];
    t.tag = tagBase + 1;
    [box addSubview:t];

    UILabel *v = [RoyalTheme labelWithFrame:CGRectMake(12, 22, 120, 24)
                                       font:[RoyalTheme fontMonoBold:17]
                                      color:[RoyalTheme textPrimary]];
    v.text = @"--";
    v.adjustsFontSizeToFitWidth = YES;
    v.minimumScaleFactor = 0.7;
    v.tag = tagBase + 2;
    [box addSubview:v];
    return v;
}

- (UIButton *)buildQuickTileWithDef:(NSDictionary *)def index:(NSUInteger)idx {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.tag = (NSInteger)idx;
    btn.accessibilityHint = [def objectForKey:@"key"];
    btn.backgroundColor = [UIColor colorWithRed:1.0 green:0.996 blue:0.986 alpha:0.90];
    btn.layer.cornerRadius = 13.0;
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [RoyalTheme borderGold].CGColor;
    [btn addTarget:self action:@selector(quickDown:) forControlEvents:UIControlEventTouchDown];
    [btn addTarget:self action:@selector(quickUp:) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [btn addTarget:self action:@selector(quickTapped:) forControlEvents:UIControlEventTouchUpInside];

    RoyalIconType iconType = (RoyalIconType)[[def objectForKey:@"icon"] integerValue];
    UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(12, 12, 34, 34)];
    badge.backgroundColor = [RoyalTheme bgChampagne];
    badge.layer.cornerRadius = 9.0;
    badge.userInteractionEnabled = NO;
    badge.tag = 801;
    UIImageView *iv = [RoyalIcon iconView:iconType size:18.0 color:[RoyalTheme accentGoldDeep]];
    iv.frame = CGRectMake(8, 8, 18, 18);
    [badge addSubview:iv];
    [btn addSubview:badge];
    [badge release];

    UILabel *t = [RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontUISemibold:14] color:[RoyalTheme textPrimary]];
    t.text = [def objectForKey:@"title"];
    t.tag = 802;
    t.userInteractionEnabled = NO;
    [btn addSubview:t];

    UILabel *s = [RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontUIRegular:11.5] color:[RoyalTheme textSecondary]];
    s.text = [def objectForKey:@"sub"];
    s.tag = 803;
    s.userInteractionEnabled = NO;
    [btn addSubview:s];

    return btn;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    [self updateStatus];
    [_pollTimer invalidate];
    _pollTimer = [NSTimer scheduledTimerWithTimeInterval:3.5 target:self selector:@selector(fetchLiveTelemetry) userInfo:nil repeats:YES];
    [self fetchLiveTelemetry];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    [_pollTimer invalidate];
    _pollTimer = nil;
}

- (void)updateStatus {
    IPSHubClient *hub = [IPSHubClient shared];
    if (hub.usbConnected) {
        [_connPill setStatusText:[NSString stringWithFormat:@"USB · %@", hub.hostName ?: @"MacBook"]
                           color:[RoyalTheme statusConnected]
                          online:YES];
        _pairBtn.hidden = (hub.deviceKeyHex.length == 64);
    } else if (hub.wifiHost.length > 0 && hub.deviceKeyHex.length == 64) {
        [_connPill setStatusText:[NSString stringWithFormat:@"Wi-Fi · %@", hub.wifiHost]
                           color:[RoyalTheme accentGoldDeep]
                          online:YES];
        _pairBtn.hidden = YES;
    } else if (hub.wifiHost.length > 0) {
        [_connPill setStatusText:@"Wi-Fi Detected (Unpaired)" color:[RoyalTheme statusWarning] online:NO];
        _pairBtn.hidden = NO;
    } else {
        [_connPill setStatusText:@"Standalone (iPad Offline)" color:[RoyalTheme statusNeutral] online:NO];
        _pairBtn.hidden = (hub.deviceKeyHex.length == 64);
    }
}

- (void)fetchLiveTelemetry {
    IPSHubClient *hub = [IPSHubClient shared];
    if (!hub.usbConnected && (hub.wifiHost.length == 0 || hub.deviceKeyHex.length != 64)) {
        _cpuValLbl.text = @"N/A";
        _ramValLbl.text = @"N/A";
        _tempValLbl.text = @"N/A";
        _netValLbl.text = @"Offline";
        _telemetryNoteLbl.text = @"Host disconnected. Calculator & Pomodoro remain active offline.";
        return;
    }

    NSDate *t0 = [NSDate date];
    [hub get:@"/api/v1/system" completion:^(NSInteger status, NSDictionary *json, NSData *rawData, NSError *error) {
        (void)rawData;
        if (!_visible) return;
        if (error || status != 200 || ![json isKindOfClass:[NSDictionary class]]) {
            _netValLbl.text = @"N/A";
            return;
        }
        double rttMs = [[NSDate date] timeIntervalSinceDate:t0] * 1000.0;
        NSDictionary *cpu = OVDict([json objectForKey:@"cpu"]);
        NSDictionary *mem = OVDict([json objectForKey:@"memory"]);
        NSDictionary *temps = OVDict([json objectForKey:@"temperatures"]);

        NSNumber *cpuPct = OVNum([cpu objectForKey:@"total_percent"]);
        NSNumber *memPct = OVNum([mem objectForKey:@"used_percent"]);
        NSNumber *pkgTemp = OVNum([temps objectForKey:@"package_c"]);

        _cpuValLbl.text = cpuPct ? [NSString stringWithFormat:@"%.0f%%", [cpuPct doubleValue]] : @"N/A";
        _ramValLbl.text = memPct ? [NSString stringWithFormat:@"%.0f%%", [memPct doubleValue]] : @"N/A";
        _tempValLbl.text = (pkgTemp && [pkgTemp doubleValue] > 0)
            ? [NSString stringWithFormat:@"%.0f°C", [pkgTemp doubleValue]] : @"N/A";
        _netValLbl.text = [NSString stringWithFormat:@"%.0f ms", rttMs];
        _telemetryNoteLbl.text = [NSString stringWithFormat:@"Connected to %@ via %@",
                                  hub.hostName ?: @"MacBook Pro",
                                  hub.transportLabel ?: @"USB"];
    }];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    if (w <= 0) return;
    CGFloat pad = 18.0;
    CGFloat cw = w - pad * 2.0;
    CGFloat y = 16.0;

    // Hero
    CGFloat heroH = (cw > 520.0) ? 104.0 : 136.0;
    _heroCard.frame = CGRectMake(pad, y, cw, heroH);
    _eyebrowLbl.frame = CGRectMake(22, 16, cw - 230, 14);
    _titleLbl.frame = CGRectMake(22, 32, cw - 230, 36);
    _subtitleLbl.frame = CGRectMake(22, 70, cw - 44, 18);

    if (cw > 520.0) {
        _connPill.frame = CGRectMake(cw - 208, 22, 186, 30);
        _pairBtn.frame = CGRectMake(cw - 144, 58, 122, 30);
    } else {
        _connPill.frame = CGRectMake(22, 94, 184, 30);
        _pairBtn.frame = CGRectMake(cw - 134, 94, 114, 30);
    }
    y += heroH + 14.0;

    // Display CTA Card
    BOOL wide = (cw > 540.0);
    CGFloat dspH = wide ? 106.0 : 154.0;
    _displayCard.frame = CGRectMake(pad, y, cw, dspH);
    CGFloat textLeft = 92.0;
    CGFloat btnW = 188.0;
    CGFloat textRight = wide ? (cw - btnW - 36.0) : (cw - 22.0);
    [_displayCard viewWithTag:501].frame = CGRectMake(20, 22, 54, 54);
    [_displayCard viewWithTag:502].frame = CGRectMake(textLeft, 18, MAX(120, textRight - textLeft), 14);
    [_displayCard viewWithTag:503].frame = CGRectMake(textLeft, 34, MAX(120, textRight - textLeft), 28);
    [_displayCard viewWithTag:504].frame = CGRectMake(textLeft, 64, MAX(120, textRight - textLeft), 34);
    _displayBtn.frame = wide
        ? CGRectMake(cw - btnW - 20, 31, btnW, 44)
        : CGRectMake(20, 102, cw - 40, 38);
    y += dspH + 14.0;

    // Telemetry Snapshot
    NSInteger tCols = (cw > 560.0) ? 4 : 2;
    NSInteger tRows = (4 + tCols - 1) / tCols;
    CGFloat telH = 54.0 + tRows * 60.0;
    _telemetryCard.frame = CGRectMake(pad, y, cw, telH);
    [_telemetryCard viewWithTag:601].frame = CGRectMake(20, 16, cw - 40, 14);
    _telemetryNoteLbl.frame = CGRectMake(20, 31, cw - 40, 16);

    CGFloat cellGap = 10.0;
    CGFloat cellW = floor((cw - 40.0 - cellGap * (tCols - 1)) / tCols);
    for (NSInteger i = 0; i < 4; i++) {
        NSInteger tagBase = 610 + i * 10;
        UIView *box = [_telemetryCard viewWithTag:tagBase];
        NSInteger r = i / tCols;
        NSInteger c = i % tCols;
        box.frame = CGRectMake(20.0 + c * (cellW + cellGap), 52.0 + r * 60.0, cellW, 52.0);
        [box viewWithTag:tagBase + 1].frame = CGRectMake(12, 8, cellW - 24, 12);
        [box viewWithTag:tagBase + 2].frame = CGRectMake(12, 22, cellW - 24, 24);
    }
    y += telH + 14.0;

    // Quick Section
    NSInteger qCols = (cw > 560.0) ? 3 : 2;
    NSInteger qRows = (NSInteger)((_quickCards.count + qCols - 1) / qCols);
    CGFloat qCardH = 74.0;
    CGFloat qH = 44.0 + qRows * (qCardH + 10.0) + 12.0;
    _quickSectionCard.frame = CGRectMake(pad, y, cw, qH);
    [_quickSectionCard viewWithTag:701].frame = CGRectMake(20, 16, cw - 40, 14);

    CGFloat qw = floor((cw - 40.0 - 10.0 * (qCols - 1)) / qCols);
    for (NSUInteger i = 0; i < _quickCards.count; i++) {
        UIButton *btn = [_quickCards objectAtIndex:i];
        NSInteger r = (NSInteger)(i / qCols);
        NSInteger c = (NSInteger)(i % qCols);
        btn.frame = CGRectMake(20.0 + c * (qw + 10.0), 38.0 + r * (qCardH + 10.0), qw, qCardH);
        [btn viewWithTag:801].frame = CGRectMake(12, 20, 34, 34);
        [btn viewWithTag:802].frame = CGRectMake(54, 16, qw - 64, 20);
        [btn viewWithTag:803].frame = CGRectMake(54, 37, qw - 64, 20);
    }
    y += qH + 92.0; // Bottom clearance above floating glass dock

    _scroll.contentSize = CGSizeMake(w, y);
}

- (void)displayTapped {
    if (_overviewDelegate && [_overviewDelegate respondsToSelector:@selector(overviewRequestDisplayPopup)]) {
        [_overviewDelegate overviewRequestDisplayPopup];
    }
}

- (void)pairTapped {
    if (_overviewDelegate && [_overviewDelegate respondsToSelector:@selector(overviewRequestPairingPrompt)]) {
        [_overviewDelegate overviewRequestPairingPrompt];
    }
}

- (void)quickDown:(UIButton *)btn {
    [RoyalSoundFeedback playTap];
    [UIView animateWithDuration:[RoyalTheme duration:0.08] animations:^{
        btn.transform = CGAffineTransformMakeScale(0.98, 0.98);
        btn.backgroundColor = [RoyalTheme bgChampagne];
    }];
}

- (void)quickUp:(UIButton *)btn {
    [UIView animateWithDuration:[RoyalTheme duration:0.14] animations:^{
        btn.transform = CGAffineTransformIdentity;
        btn.backgroundColor = [UIColor colorWithRed:1.0 green:0.996 blue:0.986 alpha:0.90];
    }];
}

- (void)quickTapped:(UIButton *)btn {
    [self quickUp:btn];
    NSString *key = btn.accessibilityHint;
    if (key && _overviewDelegate && [_overviewDelegate respondsToSelector:@selector(overviewSelectModuleKey:)]) {
        [_overviewDelegate overviewSelectModuleKey:key];
    }
}

@end
