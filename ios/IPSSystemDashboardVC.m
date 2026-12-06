#import "IPSSystemDashboardVC.h"
#import "IPSHubClient.h"
#import "RoyalTheme.h"
#import <math.h>

static NSDictionary *IPSDict(id obj) {
    return [obj isKindOfClass:[NSDictionary class]] ? (NSDictionary *)obj : nil;
}

static NSArray *IPSArray(id obj) {
    return [obj isKindOfClass:[NSArray class]] ? (NSArray *)obj : nil;
}

static NSString *IPSString(id obj, NSString *fallback) {
    if ([obj isKindOfClass:[NSString class]]) return (NSString *)obj;
    if ([obj isKindOfClass:[NSNumber class]]) return [(NSNumber *)obj stringValue];
    return fallback;
}

static BOOL IPSNum(id obj, double *outVal) {
    if (!obj || obj == [NSNull null]) return NO;
    if ([obj isKindOfClass:[NSNumber class]]) {
        double d = [(NSNumber *)obj doubleValue];
        if (isnan(d) || isinf(d)) return NO;
        if (outVal) *outVal = d;
        return YES;
    }
    if ([obj isKindOfClass:[NSString class]]) {
        NSScanner *sc = [NSScanner scannerWithString:(NSString *)obj];
        double d = 0.0;
        if ([sc scanDouble:&d] && [sc isAtEnd] && !isnan(d) && !isinf(d)) {
            if (outVal) *outVal = d;
            return YES;
        }
    }
    return NO;
}

static NSString *IPSFormatBytes(uint64_t bytes) {
    if (bytes < 1024ULL) return [NSString stringWithFormat:@"%llu B", (unsigned long long)bytes];
    if (bytes < 1024ULL * 1024ULL) return [NSString stringWithFormat:@"%.1f KB", bytes / 1024.0];
    if (bytes < 1024ULL * 1024ULL * 1024ULL) return [NSString stringWithFormat:@"%.1f MB", bytes / (1024.0 * 1024.0)];
    return [NSString stringWithFormat:@"%.2f GB", bytes / (1024.0 * 1024.0 * 1024.0)];
}

@interface IPSSparklineView : UIView
@property (nonatomic, retain) UIColor *lineColor;
- (void)pushValue:(CGFloat)val;
@end

@implementation IPSSparklineView {
    NSMutableArray *_samples;
}
@synthesize lineColor = _lineColor;

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _samples = [[NSMutableArray alloc] init];
        self.backgroundColor = [UIColor clearColor];
        self.lineColor = [RoyalTheme accentGold];
    }
    return self;
}

- (void)dealloc {
    [_samples release];
    [_lineColor release];
    [super dealloc];
}

- (void)pushValue:(CGFloat)val {
    if (isnan(val) || isinf(val)) return;
    [_samples addObject:[NSNumber numberWithDouble:MAX(0.0, MIN(100.0, (double)val))]];
    if (_samples.count > 40) [_samples removeObjectAtIndex:0];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    if (rect.size.width <= 4.0 || rect.size.height <= 6.0) return;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    CGFloat w = rect.size.width;
    CGFloat h = rect.size.height;

    // Subtle horizontal calibration rules
    CGContextSetStrokeColorWithColor(ctx, [RoyalTheme borderSubtle].CGColor);
    CGContextSetLineWidth(ctx, 1.0);
    for (int g = 1; g <= 2; g++) {
        CGFloat gy = floor(h * g / 3.0) + 0.5;
        CGContextMoveToPoint(ctx, 0, gy);
        CGContextAddLineToPoint(ctx, w, gy);
    }
    CGContextStrokePath(ctx);

    if (_samples.count < 2) return;
    UIColor *col = _lineColor ? _lineColor : [RoyalTheme accentGold];
    CGContextSetLineWidth(ctx, 2.0);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGContextSetStrokeColorWithColor(ctx, col.CGColor);

    CGFloat step = w / 39.0;
    NSUInteger count = _samples.count;
    for (NSUInteger i = 0; i < count; i++) {
        CGFloat v = [[_samples objectAtIndex:i] floatValue];
        CGFloat x = w - (count - 1 - i) * step;
        CGFloat y = h - (v / 100.0f) * (h - 6.0f) - 3.0f;
        if (i == 0) CGContextMoveToPoint(ctx, x, y);
        else CGContextAddLineToPoint(ctx, x, y);
    }
    CGContextStrokePath(ctx);
}
@end

@implementation IPSSystemDashboardVC {
    RoyalGlassView *_headerCard;
    UISegmentedControl *_rateCtrl;
    UIScrollView *_scroll;
    NSTimer *_timer;
    NSDictionary *_lastData;
    BOOL _visible;

    RoyalGlassView *_cpuCard;
    RoyalGlassView *_ramCard;
    RoyalGlassView *_coreCard;
    RoyalGlassView *_displayCard;
    NSMutableArray *_infoCards;
    RoyalGlassView *_procCard;

    IPSSparklineView *_cpuGraph;
    IPSSparklineView *_ramGraph;
    UILabel *_cpuMainLbl;
    UILabel *_tempMainLbl;
    UILabel *_ramMainLbl;
    UILabel *_dispClientLbl;
    UILabel *_dispHostLbl;
    UILabel *_gpuMainLbl;
    UILabel *_diskMainLbl;
    UILabel *_batMainLbl;
    UILabel *_netMainLbl;
    UILabel *_uptimeMainLbl;
    UILabel *_dockerMainLbl;
    UIView *_coresContainer;
    UITextView *_procText;
}

- (void)dealloc {
    [_timer invalidate];
    _timer = nil;
    [_headerCard release];
    [_rateCtrl release];
    [_scroll release];
    [_lastData release];
    [_cpuCard release];
    [_ramCard release];
    [_coreCard release];
    [_displayCard release];
    [_infoCards release];
    [_procCard release];
    [_cpuGraph release];
    [_ramGraph release];
    [_cpuMainLbl release];
    [_tempMainLbl release];
    [_ramMainLbl release];
    [_dispClientLbl release];
    [_dispHostLbl release];
    [_gpuMainLbl release];
    [_diskMainLbl release];
    [_batMainLbl release];
    [_netMainLbl release];
    [_uptimeMainLbl release];
    [_dockerMainLbl release];
    [_coresContainer release];
    [_procText release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"System Dashboard";
    self.view.backgroundColor = [UIColor clearColor];

    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];

    [self buildCardsOnce];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    [self pollNow];
    [self startTimerWithInterval:[self currentInterval]];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    [_timer invalidate];
    _timer = nil;
}

- (NSTimeInterval)currentInterval {
    NSInteger idx = _rateCtrl.selectedSegmentIndex;
    if (idx == 0) return 1.0;
    if (idx == 2) return 5.0;
    return 2.0;
}

- (void)rateChanged {
    [RoyalSoundFeedback playTap];
    if (_visible) [self startTimerWithInterval:[self currentInterval]];
}

- (void)startTimerWithInterval:(NSTimeInterval)sec {
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:sec target:self selector:@selector(pollNow) userInfo:nil repeats:YES];
}

- (UILabel *)retainedLabelWithFont:(UIFont *)font color:(UIColor *)color {
    UILabel *l = [[RoyalTheme labelWithFrame:CGRectZero font:font color:color] retain];
    l.text = @"N/A";
    return l;
}

- (void)buildCardsOnce {
    _headerCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    [_scroll addSubview:_headerCard];

    UILabel *heb = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(18, 12, 260, 12) text:@"HARDWARE TELEMETRY INSTRUMENTATION"];
    heb.tag = 101;
    [_headerCard addSubview:heb];

    UILabel *ht = [RoyalTheme labelWithFrame:CGRectMake(18, 25, 260, 28)
                                        font:[RoyalTheme fontSerifDisplay:23]
                                       color:[RoyalTheme textPrimary]];
    ht.text = @"System Dashboard";
    ht.tag = 102;
    [_headerCard addSubview:ht];

    _rateCtrl = [[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"1s", @"2s", @"5s", nil]];
    _rateCtrl.selectedSegmentIndex = 1;
    _rateCtrl.tintColor = [RoyalTheme accentGold];
    if ([_rateCtrl respondsToSelector:@selector(setTitleTextAttributes:forState:)]) {
        NSDictionary *norm = [NSDictionary dictionaryWithObject:[RoyalTheme textPrimary] forKey:UITextAttributeTextColor];
        NSDictionary *sel = [NSDictionary dictionaryWithObject:[RoyalTheme textOnGold] forKey:UITextAttributeTextColor];
        [_rateCtrl setTitleTextAttributes:norm forState:UIControlStateNormal];
        [_rateCtrl setTitleTextAttributes:sel forState:UIControlStateSelected];
    }
    [_rateCtrl addTarget:self action:@selector(rateChanged) forControlEvents:UIControlEventValueChanged];
    [_headerCard addSubview:_rateCtrl];

    _cpuMainLbl    = [self retainedLabelWithFont:[RoyalTheme fontMonoBold:26] color:[RoyalTheme textPrimary]];
    _tempMainLbl   = [self retainedLabelWithFont:[RoyalTheme fontMono:13] color:[RoyalTheme accentGoldDeep]];
    _ramMainLbl    = [self retainedLabelWithFont:[RoyalTheme fontMonoBold:18] color:[RoyalTheme textPrimary]];
    _dispClientLbl = [self retainedLabelWithFont:[RoyalTheme fontMono:12.5] color:[RoyalTheme textPrimary]];
    _dispHostLbl   = [self retainedLabelWithFont:[RoyalTheme fontMono:12.5] color:[RoyalTheme accentGoldDeep]];
    _gpuMainLbl    = [self retainedLabelWithFont:[RoyalTheme fontMono:12.5] color:[RoyalTheme textSecondary]];
    _diskMainLbl   = [self retainedLabelWithFont:[RoyalTheme fontMono:12.5] color:[RoyalTheme textPrimary]];
    _batMainLbl    = [self retainedLabelWithFont:[RoyalTheme fontMono:12.5] color:[RoyalTheme statusConnected]];
    _netMainLbl    = [self retainedLabelWithFont:[RoyalTheme fontMono:12.5] color:[RoyalTheme accentGoldDeep]];
    _uptimeMainLbl = [self retainedLabelWithFont:[RoyalTheme fontMono:12.5] color:[RoyalTheme textSecondary]];
    _dockerMainLbl = [self retainedLabelWithFont:[RoyalTheme fontMono:12.5] color:[RoyalTheme textSecondary]];

    _cpuGraph = [[IPSSparklineView alloc] initWithFrame:CGRectZero];
    _cpuGraph.lineColor = [RoyalTheme accentGold];
    _ramGraph = [[IPSSparklineView alloc] initWithFrame:CGRectZero];
    _ramGraph.lineColor = [RoyalTheme statusConnected];
    _coresContainer = [[UIView alloc] initWithFrame:CGRectZero];

    _procText = [[UITextView alloc] initWithFrame:CGRectZero];
    _procText.backgroundColor = [UIColor clearColor];
    _procText.textColor = [RoyalTheme textOnDark];
    _procText.font = [RoyalTheme fontMono:11.5];
    _procText.editable = NO;
    _procText.text = @"Waiting for host telemetry…";

    // Fixed card hierarchy built ONCE (never destroyed in viewDidLayoutSubviews)
    _cpuCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    UILabel *ct = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(16, 12, 260, 14) text:@"CPU UTILIZATION & THERMALS"];
    [_cpuCard addSubview:ct];
    [_cpuCard addSubview:_cpuMainLbl];
    [_cpuCard addSubview:_tempMainLbl];
    [_cpuCard addSubview:_cpuGraph];
    [_scroll addSubview:_cpuCard];

    _ramCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    UILabel *rt = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(16, 12, 260, 14) text:@"MEMORY & SWAP"];
    [_ramCard addSubview:rt];
    [_ramCard addSubview:_ramMainLbl];
    [_ramCard addSubview:_ramGraph];
    [_scroll addSubview:_ramCard];

    _coreCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    UILabel *cort = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(16, 12, 260, 14) text:@"PER-CORE CPU LOAD"];
    [_coreCard addSubview:cort];
    [_coreCard addSubview:_coresContainer];
    [_scroll addSubview:_coreCard];

    _displayCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
    UILabel *dt = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(16, 12, 320, 14) text:@"DISPLAY & RETINA GEOMETRY"];
    [_displayCard addSubview:dt];
    _dispClientLbl.adjustsFontSizeToFitWidth = YES;
    _dispClientLbl.minimumScaleFactor = 0.72;
    _dispHostLbl.adjustsFontSizeToFitWidth = YES;
    _dispHostLbl.minimumScaleFactor = 0.72;
    [_displayCard addSubview:_dispClientLbl];
    [_displayCard addSubview:_dispHostLbl];
    [_scroll addSubview:_displayCard];
    [self refreshClientDisplaySummary];

    _infoCards = [[NSMutableArray alloc] init];
    NSArray *titles = [NSArray arrayWithObjects:
        @"GPU ENGINE", @"STORAGE MOUNTS", @"BATTERY (MAC & IPAD)", @"NETWORK THROUGHPUT", @"UPTIME & LOAD AVG", @"DOCKER CONTAINERS", nil];
    NSArray *lbls = [NSArray arrayWithObjects:
        _gpuMainLbl, _diskMainLbl, _batMainLbl, _netMainLbl, _uptimeMainLbl, _dockerMainLbl, nil];

    for (NSUInteger i = 0; i < titles.count; i++) {
        RoyalGlassView *c = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleCard];
        UILabel *t = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(16, 12, 240, 14) text:[titles objectAtIndex:i]];
        [c addSubview:t];
        UILabel *v = [lbls objectAtIndex:i];
        v.numberOfLines = 2;
        v.adjustsFontSizeToFitWidth = YES;
        v.minimumScaleFactor = 0.72;
        [c addSubview:v];
        [_scroll addSubview:c];
        [_infoCards addObject:c];
        [c release];
    }

    _procCard = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleEspresso];
    UILabel *pt = [RoyalTheme eyebrowLabelWithFrame:CGRectMake(16, 12, 260, 14) text:@"TOP RUNNING PROCESSES"];
    pt.textColor = [RoyalTheme accentChampagne];
    [_procCard addSubview:pt];
    [_procCard addSubview:_procText];
    [_scroll addSubview:_procCard];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _scroll.frame = self.view.bounds;
    CGFloat w = _scroll.bounds.size.width;
    if (w <= 0) return;

    CGFloat pad = 18.0;
    CGFloat cw = w - pad * 2.0;
    BOOL wide = (cw > 560.0);
    CGFloat halfW = wide ? floor((cw - 14.0) / 2.0) : cw;
    CGFloat y = 14.0;

    _headerCard.frame = CGRectMake(pad, y, cw, 64.0);
    [_headerCard viewWithTag:101].frame = CGRectMake(18, 11, MAX(120, cw - 190), 12);
    [_headerCard viewWithTag:102].frame = CGRectMake(18, 24, MAX(120, cw - 190), 28);
    _rateCtrl.frame = CGRectMake(cw - 156, 16, 138, 32);
    y += 76.0;

    _cpuCard.frame = CGRectMake(pad, y, halfW, 138.0);
    _cpuMainLbl.frame = CGRectMake(16, 30, 116, 30);
    _tempMainLbl.frame = CGRectMake(132, 36, MAX(60, halfW - 148), 20);
    _cpuGraph.frame = CGRectMake(16, 68, halfW - 32, 58);

    _ramCard.frame = wide ? CGRectMake(pad + halfW + 14.0, y, halfW, 138.0) : CGRectMake(pad, y + 150.0, halfW, 138.0);
    _ramMainLbl.frame = CGRectMake(16, 30, halfW - 32, 30);
    _ramGraph.frame = CGRectMake(16, 68, halfW - 32, 58);

    y += wide ? 150.0 : 300.0;

    _coreCard.frame = CGRectMake(pad, y, cw, 118.0);
    _coresContainer.frame = CGRectMake(16, 34, cw - 32, 74);
    y += 130.0;

    _displayCard.frame = CGRectMake(pad, y, cw, 88.0);
    _dispClientLbl.frame = CGRectMake(16, 30, cw - 32, 22);
    _dispHostLbl.frame = CGRectMake(16, 54, cw - 32, 22);
    [self refreshClientDisplaySummary];
    y += 100.0;

    NSArray *lbls = [NSArray arrayWithObjects:
        _gpuMainLbl, _diskMainLbl, _batMainLbl, _netMainLbl, _uptimeMainLbl, _dockerMainLbl, nil];
    for (NSUInteger i = 0; i < _infoCards.count; i++) {
        UIView *c = [_infoCards objectAtIndex:i];
        CGFloat cx = wide ? (pad + (i % 2) * (halfW + 14.0)) : pad;
        CGFloat cy = wide ? (y + (i / 2) * 92.0) : (y + i * 92.0);
        c.frame = CGRectMake(cx, cy, halfW, 82.0);
        [[lbls objectAtIndex:i] setFrame:CGRectMake(16, 30, halfW - 32, 42)];
    }
    y += (wide ? 3 : 6) * 92.0 + 4.0;

    _procCard.frame = CGRectMake(pad, y, cw, 224.0);
    _procText.frame = CGRectMake(12, 32, cw - 24, 182.0);

    _scroll.contentSize = CGSizeMake(w, y + 224.0 + 92.0);
    [self renderCores];
}

- (void)pollNow {
    [[IPSHubClient shared] get:@"/api/v1/system" completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *err) {
        (void)raw;
        if (!_visible) return;
        NSDictionary *dict = IPSDict(json);
        if (status == 200 && dict && [[dict objectForKey:@"ok"] boolValue]) {
            [_lastData release];
            _lastData = [dict retain];
            [self updateUI];
        } else {
            _cpuMainLbl.text = @"Offline";
            _tempMainLbl.text = err ? err.localizedDescription : @"Hub disconnected";
        }
    }];
}

- (void)refreshClientDisplaySummary {
    UIScreen *scr = [UIScreen mainScreen];
    CGSize logical = scr.bounds.size;
    CGFloat sc = scr.scale;
    if (sc < 1.0f) sc = 1.0f;
    CGFloat physW = logical.width * sc;
    CGFloat physH = logical.height * sc;
    _dispClientLbl.text = [NSString stringWithFormat:@"iPad Physical: %.0f×%.0f px  ·  Logical: %.0f×%.0f pt  ·  Scale: %.1fx",
                           physW, physH, logical.width, logical.height, sc];
}

- (void)updateUI {
    if (!_lastData) return;
    [self refreshClientDisplaySummary];

    NSDictionary *disp = IPSDict([_lastData objectForKey:@"display"]);
    if (disp) {
        double sw = 2048.0, sh = 1536.0, lw = 0.0, lh = 0.0, dsc = 1.25;
        IPSNum([disp objectForKey:@"stream_width"], &sw);
        IPSNum([disp objectForKey:@"stream_height"], &sh);
        if (!IPSNum([disp objectForKey:@"virtual_logical_width"], &lw) || lw <= 0) lw = sw / dsc;
        if (!IPSNum([disp objectForKey:@"virtual_logical_height"], &lh) || lh <= 0) lh = sh / dsc;
        BOOL active = [[disp objectForKey:@"virtual_active"] boolValue];
        if (!active || !IPSNum([disp objectForKey:@"virtual_scale"], &dsc)) {
            IPSNum([disp objectForKey:@"configured_scale"], &dsc);
        }
        NSString *prof = IPSString([disp objectForKey:@"profile"], @"retina");
        NSString *mode = IPSString([disp objectForKey:@"mode"], @"extend");
        _dispHostLbl.text = [NSString stringWithFormat:@"Stream: %.0f×%.0f (%@ · %@)  ·  Logical: %.0f×%.0f  ·  Scale: %.0f%% (%.2fx)%@",
                             sw, sh, prof, mode, lw, lh, dsc * 100.0, dsc,
                             active ? @" · Live" : @""];
    } else {
        _dispHostLbl.text = @"Stream: 2048×1536 (retina) · Waiting for host display telemetry…";
    }

    // CPU
    NSDictionary *cpu = IPSDict([_lastData objectForKey:@"cpu"]);
    double cpuPct = 0.0;
    if (cpu && IPSNum([cpu objectForKey:@"total_percent"], &cpuPct)) {
        _cpuMainLbl.text = [NSString stringWithFormat:@"%.1f%%", cpuPct];
        [_cpuGraph pushValue:(CGFloat)cpuPct];
    } else {
        NSString *st = IPSString([cpu objectForKey:@"status"], @"");
        _cpuMainLbl.text = [st isEqualToString:@"warming_up"] ? @"Sampling…" : @"N/A";
    }

    // Temperature & Fans
    NSDictionary *temps = IPSDict([_lastData objectForKey:@"temperatures"]);
    NSDictionary *fans = IPSDict([_lastData objectForKey:@"fans"]);
    NSArray *fanList = IPSArray([fans objectForKey:@"fans"]);
    NSString *fanStr = @"";
    if (fanList.count > 0) {
        NSDictionary *f0 = IPSDict([fanList objectAtIndex:0]);
        double rpm = 0.0;
        if (f0 && IPSNum([f0 objectForKey:@"rpm"], &rpm)) {
            fanStr = [NSString stringWithFormat:@" · %.0f RPM", rpm];
        }
    }
    double pkgC = 0.0;
    if (temps && IPSNum([temps objectForKey:@"package_c"], &pkgC)) {
        _tempMainLbl.text = [NSString stringWithFormat:@"Pkg %.1f°C%@", pkgC, fanStr];
    } else {
        _tempMainLbl.text = [NSString stringWithFormat:@"Temp: N/A%@", fanStr];
    }

    // Memory & Swap
    NSDictionary *mem = IPSDict([_lastData objectForKey:@"memory"]);
    double ramPct = 0.0, usedB = 0.0, totB = 0.0, swPct = 0.0;
    if (mem && [IPSString([mem objectForKey:@"status"], @"") isEqualToString:@"ok"] &&
        IPSNum([mem objectForKey:@"used_percent"], &ramPct) &&
        IPSNum([mem objectForKey:@"used_bytes"], &usedB) &&
        IPSNum([mem objectForKey:@"total_bytes"], &totB)) {
        IPSNum([mem objectForKey:@"swap_percent"], &swPct);
        _ramMainLbl.text = [NSString stringWithFormat:@"%@ / %@ (%.0f%%) · Swap %.0f%%",
                            IPSFormatBytes((uint64_t)usedB), IPSFormatBytes((uint64_t)totB), ramPct, swPct];
        [_ramGraph pushValue:(CGFloat)ramPct];
    } else {
        _ramMainLbl.text = @"N/A";
    }

    // GPU
    NSDictionary *gpu = IPSDict([_lastData objectForKey:@"gpu"]);
    NSString *gpuStatus = IPSString([gpu objectForKey:@"status"], @"unavailable");
    if (!gpu || [gpuStatus isEqualToString:@"unavailable"]) {
        _gpuMainLbl.text = @"N/A";
    } else {
        double curF = 0.0, maxF = 0.0;
        NSString *curS = IPSNum([gpu objectForKey:@"cur_freq_mhz"], &curF) ? [NSString stringWithFormat:@"%.0f", curF] : @"N/A";
        NSString *maxS = IPSNum([gpu objectForKey:@"max_freq_mhz"], &maxF) ? [NSString stringWithFormat:@"%.0f", maxF] : @"N/A";
        _gpuMainLbl.text = [NSString stringWithFormat:@"%@ cur %@ / max %@ MHz · Util: N/A",
                            IPSString([gpu objectForKey:@"driver"], @"gpu"), curS, maxS];
    }

    // Disk
    NSDictionary *disk = IPSDict([_lastData objectForKey:@"disk"]);
    NSArray *mounts = IPSArray([disk objectForKey:@"mounts"]);
    if (mounts.count > 0) {
        NSDictionary *m = IPSDict([mounts objectAtIndex:0]);
        double du = 0.0, dt = 0.0, dp = 0.0;
        if (m && IPSNum([m objectForKey:@"used_bytes"], &du) && IPSNum([m objectForKey:@"total_bytes"], &dt) && IPSNum([m objectForKey:@"used_percent"], &dp)) {
            _diskMainLbl.text = [NSString stringWithFormat:@"%@: %@ / %@ (%.0f%% used)",
                                 IPSString([m objectForKey:@"path"], @"/"),
                                 IPSFormatBytes((uint64_t)du), IPSFormatBytes((uint64_t)dt), dp];
        } else {
            _diskMainLbl.text = @"N/A";
        }
    } else {
        _diskMainLbl.text = @"N/A";
    }

    // Battery
    UIDevice *dev = [UIDevice currentDevice];
    dev.batteryMonitoringEnabled = YES;
    int ipadBat = (int)(dev.batteryLevel * 100.0f);
    NSString *ipadBatStr = (ipadBat >= 0) ? [NSString stringWithFormat:@"%d%%", ipadBat] : @"N/A";
    NSDictionary *bat = IPSDict([_lastData objectForKey:@"battery"]);
    NSArray *bats = IPSArray([bat objectForKey:@"batteries"]);
    if (bats.count > 0) {
        NSDictionary *b0 = IPSDict([bats objectAtIndex:0]);
        double bp = 0.0;
        NSString *bpStr = (b0 && IPSNum([b0 objectForKey:@"percent"], &bp)) ? [NSString stringWithFormat:@"%.0f%%", bp] : @"N/A";
        NSString *bsStr = IPSString([b0 objectForKey:@"state"], @"N/A");
        _batMainLbl.text = [NSString stringWithFormat:@"Mac: %@ (%@) · iPad: %@", bpStr, bsStr, ipadBatStr];
    } else {
        _batMainLbl.text = [NSString stringWithFormat:@"Mac: N/A · iPad: %@", ipadBatStr];
    }

    // Network
    NSDictionary *net = IPSDict([_lastData objectForKey:@"network"]);
    double rx = 0.0, tx = 0.0;
    if (net && [IPSString([net objectForKey:@"status"], @"") isEqualToString:@"ok"] &&
        IPSNum([net objectForKey:@"total_rx_Bps"], &rx) && IPSNum([net objectForKey:@"total_tx_Bps"], &tx)) {
        _netMainLbl.text = [NSString stringWithFormat:@"RX: %.1f KB/s   TX: %.1f KB/s", rx / 1024.0, tx / 1024.0];
    } else {
        _netMainLbl.text = @"N/A";
    }

    // Uptime
    NSDictionary *up = IPSDict([_lastData objectForKey:@"uptime"]);
    double upSec = 0.0;
    if (up && [IPSString([up objectForKey:@"status"], @"") isEqualToString:@"ok"] && IPSNum([up objectForKey:@"uptime_seconds"], &upSec)) {
        long s = (long)upSec;
        _uptimeMainLbl.text = [NSString stringWithFormat:@"Up %ldh %ldm · Load %@ / %@ / %@",
                               s / 3600, (s % 3600) / 60,
                               IPSString([up objectForKey:@"load_1m"], @"N/A"),
                               IPSString([up objectForKey:@"load_5m"], @"N/A"),
                               IPSString([up objectForKey:@"load_15m"], @"N/A")];
    } else {
        _uptimeMainLbl.text = @"N/A";
    }

    // Docker
    NSDictionary *dock = IPSDict([_lastData objectForKey:@"docker"]);
    if (dock && [IPSString([dock objectForKey:@"status"], @"") isEqualToString:@"ok"]) {
        NSArray *c = IPSArray([dock objectForKey:@"containers"]);
        _dockerMainLbl.text = [NSString stringWithFormat:@"%lu containers detected", (unsigned long)c.count];
    } else {
        _dockerMainLbl.text = @"N/A (Docker inactive)";
    }

    // Processes
    NSDictionary *procObj = IPSDict([_lastData objectForKey:@"processes"]);
    NSArray *procs = IPSArray([procObj objectForKey:@"items"]);
    NSMutableString *ps = [NSMutableString stringWithString:@"PID     CPU%    MEM(MB)  NAME\n"];
    for (id item in procs) {
        NSDictionary *p = IPSDict(item);
        if (!p) continue;
        NSString *pidRaw = IPSString([p objectForKey:@"pid"], @"-");
        NSString *pidCol = (pidRaw.length >= 7) ? pidRaw : [pidRaw stringByPaddingToLength:7 withString:@" " startingAtIndex:0];
        double pcpu = 0.0, prss = 0.0;
        IPSNum([p objectForKey:@"cpu_percent"], &pcpu);
        IPSNum([p objectForKey:@"rss_mb"], &prss);
        NSString *pname = IPSString([p objectForKey:@"name"], @"?");
        [ps appendFormat:@"%@ %-7.1f %-8.1f %@\n", pidCol, pcpu, prss, pname];
    }
    _procText.text = ps;
    [self renderCores];
}

- (void)renderCores {
    for (UIView *v in [_coresContainer subviews]) [v removeFromSuperview];
    NSDictionary *cpu = IPSDict([_lastData objectForKey:@"cpu"]);
    NSArray *cores = IPSArray([cpu objectForKey:@"cores"]);
    if (!cores || cores.count == 0) return;

    CGFloat w = _coresContainer.bounds.size.width;
    if (w <= 10.0) return;
    CGFloat barW = floor((w - (cores.count - 1) * 8.0) / cores.count);
    if (barW < 6.0) return;

    for (NSUInteger i = 0; i < cores.count; i++) {
        NSDictionary *c = IPSDict([cores objectAtIndex:i]);
        double pct = 0.0;
        BOOL hasPct = (c && IPSNum([c objectForKey:@"percent"], &pct));
        if (!hasPct) pct = 0.0;
        CGFloat x = i * (barW + 8.0);
        UIView *track = [[UIView alloc] initWithFrame:CGRectMake(x, 0, barW, 50)];
        track.backgroundColor = [RoyalTheme bgChampagne];
        track.layer.cornerRadius = 5;
        track.layer.borderWidth = 1.0;
        track.layer.borderColor = [RoyalTheme borderSubtle].CGColor;
        CGFloat fh = MAX(3.0, (CGFloat)(pct / 100.0) * 50.0);
        UIView *fill = [[UIView alloc] initWithFrame:CGRectMake(0, 50 - fh, barW, fh)];
        fill.backgroundColor = (pct > 80.0) ? [RoyalTheme statusDanger] : ((pct > 50.0) ? [RoyalTheme statusWarning] : [RoyalTheme accentGold]);
        fill.layer.cornerRadius = 5;
        [track addSubview:fill];
        [fill release];
        [_coresContainer addSubview:track];
        [track release];

        UILabel *l = [RoyalTheme labelWithFrame:CGRectMake(x, 54, barW, 16) font:[RoyalTheme fontMonoBold:9.5] color:[RoyalTheme textSecondary]];
        l.textAlignment = UITextAlignmentCenter;
        l.text = hasPct ? [NSString stringWithFormat:@"C%lu %.0f%%", (unsigned long)i, pct]
                        : [NSString stringWithFormat:@"C%lu N/A", (unsigned long)i];
        [_coresContainer addSubview:l];
    }
}

@end
