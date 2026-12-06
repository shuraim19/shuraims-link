#import "IPSPomodoroVC.h"
#import "RoyalTheme.h"
#import "RoyalIcon.h"
#import <QuartzCore/QuartzCore.h>

static NSString * const kPomEndTSKey   = @"LINKPomodoroEndTS";
static NSString * const kPomRemKey     = @"LINKPomodoroRemaining";
static NSString * const kPomTotKey     = @"LINKPomodoroTotal";
static NSString * const kPomRunKey     = @"LINKPomodoroRunning";
static NSString * const kPomModeKey    = @"LINKPomodoroMode";
static NSString * const kPomSessKey    = @"LINKPomodoroSessions";
static NSString * const kPomChimeKey   = @"LINKPomodoroChime";

@implementation IPSPomodoroVC {
    RoyalGlassView *_headerCard;
    RoyalButton *_chimeBtn;
    RoyalGlassView *_timerCard;
    UIView *_ringHost;
    CAShapeLayer *_trackLayer;
    CAShapeLayer *_progressLayer;
    UILabel *_modeLbl;
    UILabel *_timerLbl;
    UILabel *_statsLbl;
    UIView *_btnRow;
    NSTimer *_timer;
    NSInteger _totalSeconds;
    NSInteger _remainingSeconds;
    NSInteger _sessionsCompleted;
    BOOL _running;
    BOOL _chimeEnabled;
    NSTimeInterval _endTimestamp;
    NSString *_modeName;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_timer invalidate];
    _timer = nil;
    [_headerCard release];
    [_chimeBtn release];
    [_timerCard release];
    [_ringHost release];
    [_modeLbl release];
    [_timerLbl release];
    [_statsLbl release];
    [_btnRow release];
    [_modeName release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Pomodoro Timer";
    self.view.backgroundColor = [UIColor clearColor];

    [self loadPersistedState];

    _headerCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    [self.view addSubview:_headerCard];

    UILabel *eb = [RoyalTheme eyebrowLabelWithFrame:CGRectZero text:@"OFFLINE IPAD CPU · FOCUS CADENCE"];
    eb.tag = 101;
    [_headerCard addSubview:eb];

    UILabel *title = [RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontSerifDisplay:23] color:[RoyalTheme textPrimary]];
    title.text = @"Pomodoro Timer";
    title.tag = 102;
    [_headerCard addSubview:title];

    _chimeBtn = [[RoyalButton buttonWithTitle:@"Chime On" icon:RoyalIconSoundOn style:RoyalButtonStyleChampagne frame:CGRectZero] retain];
    [_chimeBtn addTarget:self action:@selector(toggleChime) forControlEvents:UIControlEventTouchUpInside];
    [_headerCard addSubview:_chimeBtn];

    _timerCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    [self.view addSubview:_timerCard];

    _ringHost = [[UIView alloc] initWithFrame:CGRectZero];
    _ringHost.backgroundColor = [UIColor clearColor];
    [_timerCard addSubview:_ringHost];

    CGFloat rs = [[UIScreen mainScreen] scale];
    if (rs < 1.0) rs = 1.0;

    _trackLayer = [CAShapeLayer layer];
    _trackLayer.fillColor = [UIColor clearColor].CGColor;
    _trackLayer.strokeColor = [RoyalTheme borderGold].CGColor;
    _trackLayer.lineWidth = 10.0;
    _trackLayer.contentsScale = rs;
    [_ringHost.layer addSublayer:_trackLayer];

    _progressLayer = [CAShapeLayer layer];
    _progressLayer.fillColor = [UIColor clearColor].CGColor;
    _progressLayer.strokeColor = [RoyalTheme accentGold].CGColor;
    _progressLayer.lineWidth = 10.0;
    _progressLayer.lineCap = kCALineCapRound;
    _progressLayer.strokeStart = 0.0;
    _progressLayer.strokeEnd = 0.0;
    _progressLayer.contentsScale = rs;
    [_ringHost.layer addSublayer:_progressLayer];

    _modeLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontSerifTitle:19] color:[RoyalTheme accentGoldDeep]] retain];
    _modeLbl.textAlignment = UITextAlignmentCenter;
    [_timerCard addSubview:_modeLbl];

    _timerLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontMonoBold:62] color:[RoyalTheme textPrimary]] retain];
    _timerLbl.textAlignment = UITextAlignmentCenter;
    _timerLbl.adjustsFontSizeToFitWidth = YES;
    _timerLbl.minimumScaleFactor = 0.6;
    [_timerCard addSubview:_timerLbl];

    _statsLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontUIRegular:13] color:[RoyalTheme textSecondary]] retain];
    _statsLbl.textAlignment = UITextAlignmentCenter;
    [_timerCard addSubview:_statsLbl];

    _btnRow = [[UIView alloc] initWithFrame:CGRectZero];
    [self.view addSubview:_btnRow];

    NSArray *titles = [NSArray arrayWithObjects:@"Start", @"Reset", @"Focus 25m", @"Short 5m", @"Long 15m", nil];
    for (NSUInteger i = 0; i < titles.count; i++) {
        RoyalButtonStyle st = (i == 0) ? RoyalButtonStylePrimaryGold : ((i == 1) ? RoyalButtonStyleChampagne : RoyalButtonStyleGlass);
        RoyalButton *b = [RoyalButton buttonWithTitle:[titles objectAtIndex:i] style:st frame:CGRectZero];
        b.tag = (NSInteger)(100 + i);
        b.titleLabel.font = [RoyalTheme fontUISemibold:14];
        [b addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_btnRow addSubview:b];
    }

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(syncWallClock) name:UIApplicationDidBecomeActiveNotification object:nil];

    [self syncWallClock];
    [self updateChimeButton];
    [self updateUI];
    if (_running) {
        _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self syncWallClock];
    if (_running && !_timer) {
        _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    }
    [self updateUI];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_timer invalidate];
    _timer = nil;
    [self savePersistedState];
}

- (void)loadPersistedState {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    _totalSeconds = [ud integerForKey:kPomTotKey];
    if (_totalSeconds <= 0) _totalSeconds = 25 * 60;
    _remainingSeconds = ([ud objectForKey:kPomRemKey] != nil) ? [ud integerForKey:kPomRemKey] : _totalSeconds;
    _sessionsCompleted = [ud integerForKey:kPomSessKey];
    _running = [ud boolForKey:kPomRunKey];
    _endTimestamp = [ud doubleForKey:kPomEndTSKey];
    _chimeEnabled = ([ud objectForKey:kPomChimeKey] == nil) ? YES : [ud boolForKey:kPomChimeKey];
    NSString *savedMode = [ud stringForKey:kPomModeKey];
    _modeName = [(savedMode.length > 0 ? savedMode : @"Focus Session") copy];
}

- (void)savePersistedState {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setInteger:_totalSeconds forKey:kPomTotKey];
    [ud setInteger:_remainingSeconds forKey:kPomRemKey];
    [ud setInteger:_sessionsCompleted forKey:kPomSessKey];
    [ud setBool:_running forKey:kPomRunKey];
    [ud setDouble:_endTimestamp forKey:kPomEndTSKey];
    [ud setBool:_chimeEnabled forKey:kPomChimeKey];
    [ud setObject:_modeName forKey:kPomModeKey];
    [ud synchronize];
}

- (void)syncWallClock {
    if (!_running) return;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSInteger left = (NSInteger)ceil(_endTimestamp - now);
    if (left <= 0) {
        _remainingSeconds = 0;
        [_timer invalidate];
        _timer = nil;
        _running = NO;
        _sessionsCompleted++;
        if (_chimeEnabled) [RoyalSoundFeedback playChime];
        [self savePersistedState];
    } else {
        _remainingSeconds = left;
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    if (b.size.width <= 0) return;

    CGFloat pad = 20.0;
    CGFloat w = b.size.width - pad * 2.0;

    _headerCard.frame = CGRectMake(pad, 14.0, w, 64.0);
    [_headerCard viewWithTag:101].frame = CGRectMake(18, 11, MAX(140, w - 160), 12);
    [_headerCard viewWithTag:102].frame = CGRectMake(18, 24, MAX(140, w - 160), 28);
    _chimeBtn.frame = CGRectMake(w - 134, 15, 118, 34);

    CGFloat topY = 90.0;
    CGFloat btnH = 52.0;
    CGFloat bottomSafe = 86.0;
    CGFloat cardH = MAX(240.0, b.size.height - topY - btnH - bottomSafe - 16.0);
    _timerCard.frame = CGRectMake(pad, topY, w, cardH);

    CGFloat ringDia = MIN(260.0, MIN(w - 60.0, cardH - 54.0));
    ringDia = MAX(150.0, ringDia);
    CGFloat rx = floor((w - ringDia) * 0.5);
    CGFloat ry = floor((cardH - ringDia) * 0.5) - 10.0;
    _ringHost.frame = CGRectMake(rx, MAX(16.0, ry), ringDia, ringDia);

    UIBezierPath *circle = [UIBezierPath bezierPathWithArcCenter:CGPointMake(ringDia * 0.5, ringDia * 0.5)
                                                         radius:(ringDia - 14.0) * 0.5
                                                     startAngle:(CGFloat)(-M_PI_2)
                                                       endAngle:(CGFloat)(M_PI * 1.5)
                                                      clockwise:YES];
    _trackLayer.path = circle.CGPath;
    _progressLayer.path = circle.CGPath;

    _modeLbl.frame = CGRectMake(rx + 18, CGRectGetMinY(_ringHost.frame) + ringDia * 0.23, ringDia - 36, 26);
    _timerLbl.frame = CGRectMake(rx + 16, CGRectGetMinY(_ringHost.frame) + ringDia * 0.36, ringDia - 32, 72);
    _statsLbl.frame = CGRectMake(20, cardH - 36, w - 40, 22);

    _btnRow.frame = CGRectMake(pad, topY + cardH + 12.0, w, btnH);
    NSArray *subs = _btnRow.subviews;
    CGFloat gap = 10.0;
    CGFloat bw = (w - gap * (subs.count - 1)) / subs.count;
    for (NSUInteger i = 0; i < subs.count; i++) {
        [[subs objectAtIndex:i] setFrame:CGRectMake(i * (bw + gap), 0, bw, btnH)];
    }
}

- (void)toggleChime {
    _chimeEnabled = !_chimeEnabled;
    [self updateChimeButton];
    [self savePersistedState];
}

- (void)updateChimeButton {
    [_chimeBtn setTitle:_chimeEnabled ? @"Chime On" : @"Chime Muted" forState:UIControlStateNormal];
    [_chimeBtn applyRoyalStyle:_chimeEnabled ? RoyalButtonStyleChampagne : RoyalButtonStyleGlass];
    [_chimeBtn setIcon:_chimeEnabled ? RoyalIconSoundOn : RoyalIconSoundOff];
}

- (void)actionTapped:(UIButton *)sender {
    NSInteger tag = sender.tag;
    if (tag == 100) {
        if (_running) {
            [self syncWallClock];
            [_timer invalidate];
            _timer = nil;
            _running = NO;
        } else {
            if (_remainingSeconds <= 0) _remainingSeconds = _totalSeconds;
            _endTimestamp = [[NSDate date] timeIntervalSince1970] + (NSTimeInterval)_remainingSeconds;
            _running = YES;
            [_timer invalidate];
            _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(tick) userInfo:nil repeats:YES];
        }
    } else if (tag == 101) {
        [_timer invalidate];
        _timer = nil;
        _running = NO;
        _remainingSeconds = _totalSeconds;
    } else {
        [_timer invalidate];
        _timer = nil;
        _running = NO;
        [_modeName release];
        if (tag == 102) { _totalSeconds = 25 * 60; _modeName = [@"Focus Session" copy]; }
        else if (tag == 103) { _totalSeconds = 5 * 60; _modeName = [@"Short Break" copy]; }
        else { _totalSeconds = 15 * 60; _modeName = [@"Long Break" copy]; }
        _remainingSeconds = _totalSeconds;
    }
    [self savePersistedState];
    [self updateUI];
}

- (void)tick {
    [self syncWallClock];
    [self updateUI];
}

- (void)updateUI {
    _modeLbl.text = [NSString stringWithFormat:@"%@ · %@", _modeName, _running ? @"Active" : @"Ready"];
    _timerLbl.text = [NSString stringWithFormat:@"%02ld:%02ld", (long)(_remainingSeconds / 60), (long)(_remainingSeconds % 60)];
    CGFloat prog = (_totalSeconds > 0) ? (CGFloat)(_totalSeconds - _remainingSeconds) / (CGFloat)_totalSeconds : 0.0f;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _progressLayer.strokeEnd = MAX(0.0f, MIN(1.0f, prog));
    [CATransaction commit];

    _statsLbl.text = [NSString stringWithFormat:@"Completed sessions: %ld · Standalone iPad CPU timer", (long)_sessionsCompleted];
    RoyalButton *startBtn = (RoyalButton *)[_btnRow viewWithTag:100];
    [startBtn setTitle:_running ? @"Pause" : @"Start" forState:UIControlStateNormal];
    [startBtn applyRoyalStyle:_running ? RoyalButtonStyleEspresso : RoyalButtonStylePrimaryGold];
}

@end
