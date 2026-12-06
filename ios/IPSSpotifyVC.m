#import "IPSSpotifyVC.h"
#import "IPSHubClient.h"
#import "RoyalTheme.h"
#import "RoyalIcon.h"
#import <QuartzCore/QuartzCore.h>

static NSString *SPFormatTime(double secs) {
    if (secs < 0.0) secs = 0.0;
    NSInteger total = (NSInteger)floor(secs + 0.5);
    NSInteger m = total / 60;
    NSInteger s = total % 60;
    return [NSString stringWithFormat:@"%ld:%02ld", (long)m, (long)s];
}

@implementation IPSSpotifyVC {
    UIScrollView *_scroll;

    // Active Player Cards
    RoyalGlassView *_playerCard;
    RoyalGlassView *_artFrame;
    UIImageView *_artPlaceholderIcon;
    UIImageView *_artworkView;
    UILabel *_stateEyebrow;
    UILabel *_trackTitleLbl;
    UILabel *_artistLbl;
    UILabel *_albumLbl;
    RoyalButton *_openTopBtn;

    RoyalGlassView *_progressCard;
    UILabel *_elapsedLbl;
    UILabel *_durationLbl;
    UISlider *_seekSlider;
    UILabel *_seekSupportLbl;

    RoyalGlassView *_controlsCard;
    RoyalButton *_shuffleBtn;
    RoyalButton *_prevBtn;
    RoyalButton *_playPauseBtn;
    RoyalButton *_nextBtn;
    RoyalButton *_repeatBtn;
    UIImageView *_volIcon;
    UISlider *_volSlider;
    UILabel *_volLbl;

    // Graceful Offline / Not-Running Empty State
    RoyalGlassView *_emptyCard;
    UIImageView *_emptyIcon;
    UILabel *_emptyEyebrow;
    UILabel *_emptyTitleLbl;
    UILabel *_emptySubLbl;
    RoyalButton *_launchSpotifyBtn;
    RoyalButton *_retryBtn;

    // Live Playback State
    NSTimer *_pollTimer;
    NSTimer *_progressTimer;
    BOOL _visible;
    BOOL _playing;
    BOOL _running;
    BOOL _canSeek;
    BOOL _canShuffle;
    BOOL _canRepeat;
    BOOL _canVolume;
    BOOL _shuffleOn;
    NSString *_loopStatus;
    double _positionS;
    double _durationS;
    BOOL _seeking;
    BOOL _adjustingVol;
    NSString *_loadedArtID;
    NSUInteger _artGen;
}

- (id)init {
    self = [super init];
    if (self) {
        _loopStatus = [@"None" copy];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopTimersAndReleaseArtwork];
    [_scroll release];
    [_playerCard release];
    [_artFrame release];
    [_artPlaceholderIcon release];
    [_artworkView release];
    [_stateEyebrow release];
    [_trackTitleLbl release];
    [_artistLbl release];
    [_albumLbl release];
    [_openTopBtn release];
    [_progressCard release];
    [_elapsedLbl release];
    [_durationLbl release];
    [_seekSlider release];
    [_seekSupportLbl release];
    [_controlsCard release];
    [_shuffleBtn release];
    [_prevBtn release];
    [_playPauseBtn release];
    [_nextBtn release];
    [_repeatBtn release];
    [_volIcon release];
    [_volSlider release];
    [_volLbl release];
    [_emptyCard release];
    [_emptyIcon release];
    [_emptyEyebrow release];
    [_emptyTitleLbl release];
    [_emptySubLbl release];
    [_launchSpotifyBtn release];
    [_retryBtn release];
    [_loopStatus release];
    [_loadedArtID release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Spotify";
    self.view.backgroundColor = [UIColor clearColor];

    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.alwaysBounceVertical = YES;
    _scroll.showsVerticalScrollIndicator = YES;
    [self.view addSubview:_scroll];

    // 1. Main Now-Playing Royal Glass Card
    _playerCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleElevated];
    [_scroll addSubview:_playerCard];

    _artFrame = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleEspresso];
    _artFrame.cornerRadius = 18.0;
    _artFrame.clipsToBounds = YES;
    [_playerCard addSubview:_artFrame];

    _artPlaceholderIcon = [[RoyalIcon iconView:RoyalIconSpotify size:64.0 color:[RoyalTheme accentChampagne]] retain];
    [_artFrame addSubview:_artPlaceholderIcon];

    _artworkView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _artworkView.contentMode = UIViewContentModeScaleAspectFill;
    _artworkView.clipsToBounds = YES;
    _artworkView.hidden = YES;
    [_artFrame addSubview:_artworkView];

    _stateEyebrow = [[RoyalTheme eyebrowLabelWithFrame:CGRectZero text:@"MACBOOK AUDIO BRIDGE · SPOTIFY"] retain];
    [_playerCard addSubview:_stateEyebrow];

    _openTopBtn = [[RoyalButton buttonWithTitle:@"Raise App" style:RoyalButtonStyleChampagne frame:CGRectZero] retain];
    _openTopBtn.titleLabel.font = [RoyalTheme fontUISemibold:11.5];
    [_openTopBtn addTarget:self action:@selector(launchSpotifyTapped) forControlEvents:UIControlEventTouchUpInside];
    [_playerCard addSubview:_openTopBtn];

    _trackTitleLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontSerifDisplay:26] color:[RoyalTheme textPrimary]] retain];
    _trackTitleLbl.numberOfLines = 2;
    _trackTitleLbl.adjustsFontSizeToFitWidth = YES;
    _trackTitleLbl.minimumScaleFactor = 0.72;
    _trackTitleLbl.text = @"No Track Playing";
    [_playerCard addSubview:_trackTitleLbl];

    _artistLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontUISemibold:15.5] color:[RoyalTheme accentGoldDeep]] retain];
    _artistLbl.numberOfLines = 1;
    _artistLbl.adjustsFontSizeToFitWidth = YES;
    _artistLbl.minimumScaleFactor = 0.78;
    _artistLbl.text = @"Spotify";
    [_playerCard addSubview:_artistLbl];

    _albumLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontUIRegular:13.5] color:[RoyalTheme textSecondary]] retain];
    _albumLbl.numberOfLines = 2;
    _albumLbl.text = @"Playback runs cleanly on your MacBook Pro";
    [_playerCard addSubview:_albumLbl];

    // 2. Progress & Seek Card
    _progressCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    [_scroll addSubview:_progressCard];

    _elapsedLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontMonoBold:12.5] color:[RoyalTheme textPrimary]] retain];
    _elapsedLbl.text = @"0:00";
    [_progressCard addSubview:_elapsedLbl];

    _seekSupportLbl = [[RoyalTheme eyebrowLabelWithFrame:CGRectZero text:@"PLAYBACK PROGRESS"] retain];
    _seekSupportLbl.textAlignment = UITextAlignmentCenter;
    [_progressCard addSubview:_seekSupportLbl];

    _durationLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontMono:12.5] color:[RoyalTheme textSecondary]] retain];
    _durationLbl.text = @"0:00";
    _durationLbl.textAlignment = UITextAlignmentRight;
    [_progressCard addSubview:_durationLbl];

    _seekSlider = [[UISlider alloc] initWithFrame:CGRectZero];
    _seekSlider.minimumValue = 0.0;
    _seekSlider.maximumValue = 1.0;
    _seekSlider.value = 0.0;
    if ([_seekSlider respondsToSelector:@selector(setMinimumTrackTintColor:)]) {
        _seekSlider.minimumTrackTintColor = [RoyalTheme accentGold];
        _seekSlider.maximumTrackTintColor = [RoyalTheme bgChampagne];
    }
    [_seekSlider addTarget:self action:@selector(seekDragBegan) forControlEvents:UIControlEventTouchDown];
    [_seekSlider addTarget:self action:@selector(seekDragChanged) forControlEvents:UIControlEventValueChanged];
    [_seekSlider addTarget:self action:@selector(seekDragEnded) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [_progressCard addSubview:_seekSlider];

    // 3. Playback Controls & Volume Card
    _controlsCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStylePanel];
    [_scroll addSubview:_controlsCard];

    _shuffleBtn = [[RoyalButton buttonWithTitle:@"Shuffle" style:RoyalButtonStyleGlass frame:CGRectZero] retain];
    _shuffleBtn.titleLabel.font = [RoyalTheme fontUISemibold:12];
    [_shuffleBtn addTarget:self action:@selector(shuffleTapped) forControlEvents:UIControlEventTouchUpInside];
    [_controlsCard addSubview:_shuffleBtn];

    _prevBtn = [[RoyalButton buttonWithTitle:@"Prev" style:RoyalButtonStyleChampagne frame:CGRectZero] retain];
    [_prevBtn addTarget:self action:@selector(prevTapped) forControlEvents:UIControlEventTouchUpInside];
    [_controlsCard addSubview:_prevBtn];

    _playPauseBtn = [[RoyalButton buttonWithTitle:@"Play" style:RoyalButtonStylePrimaryGold frame:CGRectZero] retain];
    _playPauseBtn.titleLabel.font = [RoyalTheme fontSerifTitle:18];
    [_playPauseBtn addTarget:self action:@selector(playPauseTapped) forControlEvents:UIControlEventTouchUpInside];
    [_controlsCard addSubview:_playPauseBtn];

    _nextBtn = [[RoyalButton buttonWithTitle:@"Next" style:RoyalButtonStyleChampagne frame:CGRectZero] retain];
    [_nextBtn addTarget:self action:@selector(nextTapped) forControlEvents:UIControlEventTouchUpInside];
    [_controlsCard addSubview:_nextBtn];

    _repeatBtn = [[RoyalButton buttonWithTitle:@"Repeat: Off" style:RoyalButtonStyleGlass frame:CGRectZero] retain];
    _repeatBtn.titleLabel.font = [RoyalTheme fontUISemibold:12];
    [_repeatBtn addTarget:self action:@selector(repeatTapped) forControlEvents:UIControlEventTouchUpInside];
    [_controlsCard addSubview:_repeatBtn];

    _volIcon = [[RoyalIcon iconView:RoyalIconSoundOn size:18.0 color:[RoyalTheme accentGoldDeep]] retain];
    [_controlsCard addSubview:_volIcon];

    _volSlider = [[UISlider alloc] initWithFrame:CGRectZero];
    _volSlider.minimumValue = 0.0;
    _volSlider.maximumValue = 1.0;
    _volSlider.value = 0.8;
    if ([_volSlider respondsToSelector:@selector(setMinimumTrackTintColor:)]) {
        _volSlider.minimumTrackTintColor = [RoyalTheme accentGold];
        _volSlider.maximumTrackTintColor = [RoyalTheme bgChampagne];
    }
    [_volSlider addTarget:self action:@selector(volBegan) forControlEvents:UIControlEventTouchDown];
    [_volSlider addTarget:self action:@selector(volChanged) forControlEvents:UIControlEventValueChanged];
    [_volSlider addTarget:self action:@selector(volEnded) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [_controlsCard addSubview:_volSlider];

    _volLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontMonoBold:12] color:[RoyalTheme textSecondary]] retain];
    _volLbl.text = @"80%";
    _volLbl.textAlignment = UITextAlignmentRight;
    [_controlsCard addSubview:_volLbl];

    // 4. Graceful Empty / Not-Running Card
    _emptyCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleElevated];
    [_scroll addSubview:_emptyCard];

    _emptyIcon = [[RoyalIcon iconView:RoyalIconSpotify size:64.0 color:[RoyalTheme accentGoldDeep]] retain];
    [_emptyCard addSubview:_emptyIcon];

    _emptyEyebrow = [[RoyalTheme eyebrowLabelWithFrame:CGRectZero text:@"MACBOOK MPRIS INTEGRATION"] retain];
    _emptyEyebrow.textAlignment = UITextAlignmentCenter;
    [_emptyCard addSubview:_emptyEyebrow];

    _emptyTitleLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontSerifDisplay:24] color:[RoyalTheme textPrimary]] retain];
    _emptyTitleLbl.textAlignment = UITextAlignmentCenter;
    _emptyTitleLbl.text = @"Spotify Is Not Running";
    [_emptyCard addSubview:_emptyTitleLbl];

    _emptySubLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontUIRegular:13.5] color:[RoyalTheme textSecondary]] retain];
    _emptySubLbl.textAlignment = UITextAlignmentCenter;
    _emptySubLbl.numberOfLines = 3;
    _emptySubLbl.text = @"Open Spotify on your MacBook Pro to inspect track details, album artwork, playback progress, shuffle, repeat, and volume.";
    [_emptyCard addSubview:_emptySubLbl];

    _launchSpotifyBtn = [[RoyalButton buttonWithTitle:@"Open Spotify" icon:RoyalIconSpotify style:RoyalButtonStylePrimaryGold frame:CGRectZero] retain];
    [_launchSpotifyBtn addTarget:self action:@selector(launchSpotifyTapped) forControlEvents:UIControlEventTouchUpInside];
    [_emptyCard addSubview:_launchSpotifyBtn];

    _retryBtn = [[RoyalButton buttonWithTitle:@"Refresh" icon:RoyalIconRefresh style:RoyalButtonStyleChampagne frame:CGRectZero] retain];
    [_retryBtn addTarget:self action:@selector(refreshStatus) forControlEvents:UIControlEventTouchUpInside];
    [_emptyCard addSubview:_retryBtn];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appDidEnterBackground)
                                                 name:UIApplicationDidEnterBackgroundNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appWillEnterForeground)
                                                 name:UIApplicationWillEnterForegroundNotification object:nil];

    [self updateVisibleState];
}

- (void)stopTimersAndReleaseArtwork {
    _visible = NO;
    _artGen++;
    [_pollTimer invalidate];
    _pollTimer = nil;
    [_progressTimer invalidate];
    _progressTimer = nil;
    _artworkView.image = nil;
    _artworkView.hidden = YES;
    _artPlaceholderIcon.hidden = NO;
    [_loadedArtID release];
    _loadedArtID = nil;
}

- (void)startTimers {
    [_pollTimer invalidate];
    _pollTimer = [NSTimer scheduledTimerWithTimeInterval:1.5 target:self selector:@selector(refreshStatus) userInfo:nil repeats:YES];
    [_progressTimer invalidate];
    _progressTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(tickProgress) userInfo:nil repeats:YES];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    [self startTimers];
    [self refreshStatus];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopTimersAndReleaseArtwork];
}

- (void)appDidEnterBackground {
    [self stopTimersAndReleaseArtwork];
}

- (void)appWillEnterForeground {
    if (self.isViewLoaded && self.view.window) {
        _visible = YES;
        [self startTimers];
        [self refreshStatus];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    if (w <= 0 || h <= 0) return;

    CGFloat pad = 20.0;
    CGFloat cw = w - pad * 2.0;
    BOOL wide = (cw >= 580.0);

    // Empty Card centered cleanly
    CGFloat empW = MIN(560.0, cw);
    CGFloat empH = 320.0;
    CGFloat empY = MAX(22.0, floor((h - 90.0 - empH) * 0.42));
    _emptyCard.frame = CGRectMake(floor((w - empW) * 0.5), empY, empW, empH);
    _emptyIcon.frame = CGRectMake(floor((empW - 64.0) * 0.5), 28.0, 64.0, 64.0);
    _emptyEyebrow.frame = CGRectMake(24.0, 104.0, empW - 48.0, 14.0);
    _emptyTitleLbl.frame = CGRectMake(24.0, 122.0, empW - 48.0, 32.0);
    _emptySubLbl.frame = CGRectMake(32.0, 160.0, empW - 64.0, 58.0);
    CGFloat btnPairW = MIN(360.0, empW - 48.0);
    CGFloat launchW = floor(btnPairW * 0.62);
    CGFloat retryW = btnPairW - launchW - 12.0;
    CGFloat btnX = floor((empW - btnPairW) * 0.5);
    _launchSpotifyBtn.frame = CGRectMake(btnX, 238.0, launchW, 44.0);
    _retryBtn.frame = CGRectMake(btnX + launchW + 12.0, 238.0, retryW, 44.0);

    // Player Cards Layout
    CGFloat y = 18.0;
    CGFloat artSize = wide ? 210.0 : MIN(220.0, cw - 60.0);
    CGFloat pH = wide ? (artSize + 44.0) : (artSize + 190.0);
    _playerCard.frame = CGRectMake(pad, y, cw, pH);
    if (wide) {
        _artFrame.frame = CGRectMake(22.0, 22.0, artSize, artSize);
        CGFloat tx = 22.0 + artSize + 24.0;
        CGFloat tw = cw - tx - 22.0;
        _stateEyebrow.frame = CGRectMake(tx, 26.0, tw - 110.0, 14.0);
        _openTopBtn.frame = CGRectMake(cw - 118.0, 20.0, 96.0, 30.0);
        _trackTitleLbl.frame = CGRectMake(tx, 54.0, tw, 68.0);
        _artistLbl.frame = CGRectMake(tx, 130.0, tw, 24.0);
        _albumLbl.frame = CGRectMake(tx, 160.0, tw, 44.0);
    } else {
        _artFrame.frame = CGRectMake(floor((cw - artSize) * 0.5), 20.0, artSize, artSize);
        CGFloat iy = 20.0 + artSize + 16.0;
        _stateEyebrow.frame = CGRectMake(20.0, iy + 4.0, cw - 134.0, 14.0);
        _openTopBtn.frame = CGRectMake(cw - 114.0, iy - 2.0, 94.0, 28.0);
        _trackTitleLbl.frame = CGRectMake(20.0, iy + 26.0, cw - 40.0, 62.0);
        _artistLbl.frame = CGRectMake(20.0, iy + 92.0, cw - 40.0, 22.0);
        _albumLbl.frame = CGRectMake(20.0, iy + 116.0, cw - 40.0, 38.0);
    }
    _artworkView.frame = _artFrame.bounds;
    _artPlaceholderIcon.frame = CGRectMake(floor((artSize - 64.0) * 0.5), floor((artSize - 64.0) * 0.5), 64.0, 64.0);
    y += pH + 14.0;

    // Progress Card
    CGFloat prH = 88.0;
    _progressCard.frame = CGRectMake(pad, y, cw, prH);
    _elapsedLbl.frame = CGRectMake(22.0, 16.0, 74.0, 18.0);
    _seekSupportLbl.frame = CGRectMake(100.0, 18.0, cw - 200.0, 14.0);
    _durationLbl.frame = CGRectMake(cw - 96.0, 16.0, 74.0, 18.0);
    _seekSlider.frame = CGRectMake(22.0, 42.0, cw - 44.0, 32.0);
    y += prH + 14.0;

    // Controls Card
    CGFloat ctrlH = 136.0;
    _controlsCard.frame = CGRectMake(pad, y, cw, ctrlH);
    CGFloat rowW = MIN(560.0, cw - 36.0);
    CGFloat rx = floor((cw - rowW) * 0.5);
    CGFloat sideBtnW = floor(rowW * 0.16);
    CGFloat navBtnW = floor(rowW * 0.15);
    CGFloat ppBtnW = rowW - (sideBtnW * 2.0 + navBtnW * 2.0 + 32.0);
    CGFloat cx = rx;
    _shuffleBtn.frame = CGRectMake(cx, 20.0, sideBtnW, 42.0); cx += sideBtnW + 8.0;
    _prevBtn.frame = CGRectMake(cx, 20.0, navBtnW, 42.0); cx += navBtnW + 8.0;
    _playPauseBtn.frame = CGRectMake(cx, 16.0, ppBtnW, 50.0); cx += ppBtnW + 8.0;
    _nextBtn.frame = CGRectMake(cx, 20.0, navBtnW, 42.0); cx += navBtnW + 8.0;
    _repeatBtn.frame = CGRectMake(cx, 20.0, sideBtnW, 42.0);

    _volIcon.frame = CGRectMake(rx, 86.0, 20.0, 20.0);
    _volSlider.frame = CGRectMake(rx + 30.0, 81.0, rowW - 88.0, 30.0);
    _volLbl.frame = CGRectMake(rx + rowW - 52.0, 86.0, 52.0, 20.0);
    y += ctrlH + 92.0;

    _scroll.contentSize = CGSizeMake(w, y);
}

- (void)updateVisibleState {
    BOOL showPlayer = _running;
    _playerCard.hidden = !showPlayer;
    _progressCard.hidden = !showPlayer;
    _controlsCard.hidden = !showPlayer;
    _emptyCard.hidden = showPlayer;
}

- (void)tickProgress {
    if (!_visible || !_running || !_playing || _seeking) return;
    if (_durationS > 0.0 && _positionS < _durationS) {
        _positionS = MIN(_durationS, _positionS + 1.0);
        _elapsedLbl.text = SPFormatTime(_positionS);
        _seekSlider.value = (float)_positionS;
    }
}

- (void)refreshStatus {
    if (!_visible) return;
    IPSHubClient *hub = [IPSHubClient shared];
    if (!hub.usbConnected && (hub.wifiHost.length == 0 || hub.deviceKeyHex.length != 64)) {
        _running = NO;
        _playing = NO;
        [self updateVisibleState];
        _emptyTitleLbl.text = @"MacBook Not Connected";
        _emptySubLbl.text = @"Connect your iPad via USB or pair over Wi-Fi to control Spotify playback on your MacBook Pro.";
        _launchSpotifyBtn.enabled = NO;
        _launchSpotifyBtn.alpha = 0.55;
        return;
    }

    _launchSpotifyBtn.enabled = YES;
    _launchSpotifyBtn.alpha = 1.0;

    [hub get:@"/api/v1/spotify/status" completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *err) {
        (void)raw;
        if (!_visible) return;
        if (err || status != 200 || ![json isKindOfClass:[NSDictionary class]]) {
            _running = NO;
            [self updateVisibleState];
            _emptyTitleLbl.text = @"Host Spotify Bridge Offline";
            _emptySubLbl.text = @"Ensure LINK Hub v0.5.1 is running on your MacBook Pro.";
            return;
        }
        [self applyStatusJSON:json];
    }];
}

- (void)applyStatusJSON:(NSDictionary *)json {
    if (!_visible || ![json isKindOfClass:[NSDictionary class]]) return;
    BOOL running = [[json objectForKey:@"running"] boolValue];
    _running = running;
    [self updateVisibleState];

    if (!running) {
        _playing = NO;
        _artworkView.image = nil;
        _artworkView.hidden = YES;
        _artPlaceholderIcon.hidden = NO;
        [_loadedArtID release];
        _loadedArtID = nil;
        BOOL installed = [[json objectForKey:@"installed"] boolValue];
        _emptyTitleLbl.text = installed ? @"Spotify Is Not Running" : @"Spotify Not Detected";
        _emptySubLbl.text = installed
            ? @"Tap Open Spotify to launch the MacBook client cleanly and start streaming playback status."
            : @"Install Spotify on your MacBook Pro to control playback over MPRIS.";
        _launchSpotifyBtn.enabled = installed;
        _launchSpotifyBtn.alpha = installed ? 1.0 : 0.5;
        return;
    }

    NSString *pb = [json objectForKey:@"playback_status"];
    _playing = [pb isKindOfClass:[NSString class]] && [pb isEqualToString:@"Playing"];
    _stateEyebrow.text = _playing ? @"NOW PLAYING ON MACBOOK" : [NSString stringWithFormat:@"SPOTIFY · %@", [(pb ?: @"PAUSED") uppercaseString]];
    [_playPauseBtn setTitle:(_playing ? @"Pause" : @"Play") forState:UIControlStateNormal];

    NSString *title = [json objectForKey:@"title"];
    NSString *artist = [json objectForKey:@"artist"];
    NSString *album = [json objectForKey:@"album"];
    _trackTitleLbl.text = (title.length > 0) ? title : @"Spotify Ready";
    _artistLbl.text = (artist.length > 0) ? artist : @"Unknown Artist";
    _albumLbl.text = (album.length > 0) ? album : @"Single / Stream";

    _durationS = [[json objectForKey:@"duration_s"] doubleValue];
    _positionS = [[json objectForKey:@"position_s"] doubleValue];
    _canSeek = [[json objectForKey:@"supported_seek"] boolValue];
    if (!_seeking) {
        _seekSlider.maximumValue = (float)MAX(1.0, _durationS);
        _seekSlider.value = (float)MAX(0.0, MIN(_seekSlider.maximumValue, _positionS));
        _elapsedLbl.text = SPFormatTime(_positionS);
        _durationLbl.text = SPFormatTime(_durationS);
    }
    _seekSlider.enabled = (_canSeek && _durationS > 0.0);
    _seekSupportLbl.text = _seekSlider.enabled ? @"SCRUB POSITION" : @"PLAYBACK PROGRESS";

    _prevBtn.enabled = [[json objectForKey:@"can_prev"] boolValue];
    _prevBtn.alpha = _prevBtn.enabled ? 1.0 : 0.5;
    _nextBtn.enabled = [[json objectForKey:@"can_next"] boolValue];
    _nextBtn.alpha = _nextBtn.enabled ? 1.0 : 0.5;

    _canShuffle = [[json objectForKey:@"supported_shuffle"] boolValue];
    _shuffleOn = [[json objectForKey:@"shuffle"] boolValue];
    _shuffleBtn.enabled = _canShuffle;
    _shuffleBtn.alpha = _canShuffle ? (_shuffleOn ? 1.0 : 0.78) : 0.42;
    [_shuffleBtn setTitle:(_shuffleOn ? @"Shuffle On" : @"Shuffle") forState:UIControlStateNormal];

    _canRepeat = [[json objectForKey:@"supported_repeat"] boolValue];
    NSString *loop = [json objectForKey:@"loop_status"];
    [_loopStatus release];
    _loopStatus = [(loop.length > 0 ? loop : @"None") copy];
    _repeatBtn.enabled = _canRepeat;
    _repeatBtn.alpha = _canRepeat ? ([_loopStatus isEqualToString:@"None"] ? 0.78 : 1.0) : 0.42;
    NSString *repText = @"Repeat";
    if ([_loopStatus isEqualToString:@"Track"]) repText = @"Repeat: 1";
    else if ([_loopStatus isEqualToString:@"Playlist"]) repText = @"Repeat: All";
    [_repeatBtn setTitle:repText forState:UIControlStateNormal];

    _canVolume = [[json objectForKey:@"supported_volume"] boolValue];
    id volObj = [json objectForKey:@"volume"];
    _volSlider.enabled = _canVolume;
    _volSlider.alpha = _canVolume ? 1.0 : 0.45;
    if (_canVolume && [volObj isKindOfClass:[NSNumber class]]) {
        if (!_adjustingVol) {
            float v = MAX(0.0f, MIN(1.0f, [volObj floatValue]));
            _volSlider.value = v;
            _volLbl.text = [NSString stringWithFormat:@"%d%%", (int)lroundf(v * 100.0f)];
        }
    } else {
        _volLbl.text = @"N/A";
    }

    NSString *artID = [json objectForKey:@"art_id"];
    BOOL hasArt = [[json objectForKey:@"has_artwork"] boolValue];
    if (!hasArt || artID.length == 0) {
        _artworkView.image = nil;
        _artworkView.hidden = YES;
        _artPlaceholderIcon.hidden = NO;
        [_loadedArtID release];
        _loadedArtID = nil;
    } else if (!_loadedArtID || ![_loadedArtID isEqualToString:artID]) {
        [_loadedArtID release];
        _loadedArtID = [artID copy];
        NSUInteger expectedGen = ++_artGen;
        [[IPSHubClient shared] get:@"/api/v1/spotify/artwork" completion:^(NSInteger st, NSDictionary *j, NSData *raw, NSError *e) {
            (void)j;
            if (!_visible || expectedGen != _artGen) return;
            if (!e && st == 200 && raw.length > 0) {
                UIImage *img = [UIImage imageWithData:raw];
                if (img) {
                    _artworkView.image = img;
                    _artworkView.hidden = NO;
                    _artPlaceholderIcon.hidden = YES;
                    return;
                }
            }
            _artworkView.image = nil;
            _artworkView.hidden = YES;
            _artPlaceholderIcon.hidden = NO;
        }];
    }
}

#pragma mark - Actions

- (void)sendAction:(NSString *)action extra:(NSDictionary *)extra {
    NSMutableDictionary *body = [NSMutableDictionary dictionaryWithObject:action forKey:@"action"];
    if (extra) [body addEntriesFromDictionary:extra];
    [[IPSHubClient shared] post:@"/api/v1/spotify/action" json:body completion:^(NSInteger st, NSDictionary *json, NSData *raw, NSError *e) {
        (void)raw;
        if (_visible && !e && st == 200 && [json isKindOfClass:[NSDictionary class]]) {
            [self applyStatusJSON:json];
        }
    }];
}

- (void)playPauseTapped {
    [RoyalSoundFeedback playTap];
    [self sendAction:@"play_pause" extra:nil];
}

- (void)prevTapped {
    [RoyalSoundFeedback playTap];
    [self sendAction:@"previous" extra:nil];
}

- (void)nextTapped {
    [RoyalSoundFeedback playTap];
    [self sendAction:@"next" extra:nil];
}

- (void)shuffleTapped {
    [RoyalSoundFeedback playTap];
    [self sendAction:@"shuffle" extra:[NSDictionary dictionaryWithObject:[NSNumber numberWithBool:!_shuffleOn] forKey:@"value"]];
}

- (void)repeatTapped {
    [RoyalSoundFeedback playTap];
    [self sendAction:@"repeat" extra:nil];
}

- (void)launchSpotifyTapped {
    [RoyalSoundFeedback playConfirm];
    [[IPSHubClient shared] post:@"/api/v1/spotify/launch" json:[NSDictionary dictionary] completion:^(NSInteger st, NSDictionary *json, NSData *raw, NSError *e) {
        (void)raw; (void)e;
        if (_visible && st == 200 && [json isKindOfClass:[NSDictionary class]]) {
            [self applyStatusJSON:json];
        }
        [self performSelector:@selector(refreshStatus) withObject:nil afterDelay:1.2];
    }];
}

- (void)seekDragBegan { _seeking = YES; }

- (void)seekDragChanged {
    _elapsedLbl.text = SPFormatTime((double)_seekSlider.value);
}

- (void)seekDragEnded {
    double pos = (double)_seekSlider.value;
    _seeking = NO;
    _positionS = pos;
    [self sendAction:@"seek" extra:[NSDictionary dictionaryWithObject:[NSNumber numberWithDouble:pos] forKey:@"position_s"]];
}

- (void)volBegan { _adjustingVol = YES; }

- (void)volChanged {
    _volLbl.text = [NSString stringWithFormat:@"%d%%", (int)lroundf(_volSlider.value * 100.0f)];
}

- (void)volEnded {
    float v = MAX(0.0f, MIN(1.0f, _volSlider.value));
    _adjustingVol = NO;
    [self sendAction:@"volume" extra:[NSDictionary dictionaryWithObject:[NSNumber numberWithFloat:v] forKey:@"level"]];
}

@end
