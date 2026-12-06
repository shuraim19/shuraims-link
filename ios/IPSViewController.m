#import "IPSViewController.h"
#import "StreamClient.h"
#import "IPSGLCanvas.h"
#import "IPSSettingsPanel.h"
#import "IPSDiscovery.h"
#import "IPSCrypto.h"
#import "IPSHubClient.h"
#import <QuartzCore/QuartzCore.h>

/// Defaults key for an address entered by hand. Absent means "find the Mac
/// over Bonjour".
static NSString * const kHostKey = @"IPSHost";
/// Defaults keys for this iPad's identity. The device key comes from
/// pairing (over USB, or with the PIN) and proves who we are to the Mac on
/// every Wi-Fi connection. The PIN itself is never stored.
static NSString * const kDeviceIDKey = @"IPSDeviceID";
static NSString * const kDeviceKeyKey = @"IPSDeviceKey";

@protocol IPSNativeTouchSink <NSObject>
- (void)forwardTouches:(NSSet *)touches phase:(NSString *)phase;
@end
@interface IPSNativeTouchView : UIView
@property(nonatomic,assign) id<IPSNativeTouchSink> touchSink;
@end
@implementation IPSNativeTouchView
@synthesize touchSink;
- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    [touchSink forwardTouches:touches phase:@"down"];
}
- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    [touchSink forwardTouches:touches phase:@"move"];
}
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    [touchSink forwardTouches:touches phase:@"up"];
}
- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    [touchSink forwardTouches:touches phase:@"up"];
}
@end
@interface IPSViewController () <IPSSettingsPanelDelegate, IPSDiscoveryDelegate, StreamClientDelegate,
                                 UIAlertViewDelegate, UITextFieldDelegate, IPSNativeTouchSink>
@end

@implementation IPSViewController {
    UITouch *_touchSlots[10]; // non-owning while touch is active
    IPSSettingsPanel *_panel;
    IPSDiscovery *_discovery;
    NSString *_host;            // address the Wi-Fi client is using now
    NSString *_manualHost;      // entered in the panel; nil means automatic
    NSString *_discoveredHost;  // last address found over Bonjour
    NSString *_code;            // PIN typed for pairing; memory only
    NSString *_deviceID;        // this iPad's identity, 32 hex chars
    NSData *_deviceKey;         // from pairing; nil until paired
    UIAlertView *_impostorAlert;
    // The Mac refused our code. Wi-Fi retries stop until a new code is
    // entered: retrying with a bad code would count as guessing and lock
    // this iPad out.
    BOOL _authBlocked;
    NSString *_authMessage;     // last "auth=..." from the Mac

    // USB first: in USB mode Wi-Fi isn't tried until this moment, giving
    // the Mac a few seconds to reach us over the cable. With the cable
    // attached the iPad then never needs a pairing code.
    CFAbsoluteTime _usbGraceUntil;

    // Pairing code popup, shown only when Wi-Fi is the only way in.
    UIAlertView *_codeAlert;
    BOOL _codePromptDismissed;  // user closed it; don't pop it up again unasked
    uint16_t _wifiPort;
    uint16_t _usbPort;
    StreamClient *_client;      // the active connection (one of the two below)
    StreamClient *_wifiClient;
    StreamClient *_usbClient;
    IPSGLCanvas *_glCanvas;
    BOOL _hasFirstFrame;
    CADisplayLink *_displayLink;

    // The Mac's mouse cursor, drawn here as its own layer instead of inside
    // the video, so it stays smooth while frames are late. Position is
    // normalized to the picture (0-10000); -1 means the pointer is off the
    // mirrored display.
    CALayer *_cursorLayer;
    BOOL _cursorOverlay;        // the Mac is sending cursor messages
    int _cursorX, _cursorY;
    int _cursorHotX, _cursorHotY, _cursorPixelsW, _cursorPixelsH;
    BOOL _cursorMoved;          // position changed since the last tick

    UILabel *_statusLabel;

    // Sequence of the last frame put on screen; stops us re-uploading the
    // same frame. No point running the compositor when nothing new arrived.
    uint64_t _displayedSequence;

    // fps measurement
    NSUInteger _drawnFrames;
    CFAbsoluteTime _lastStatsUpdate;
    NSUInteger _lastReceivedCount;
    uint64_t _lastByteCount;
    BOOL _usingUSB;         // frames are coming over USB right now

    // Link mode, shared with the Mac: YES = USB when the cable is attached,
    // Wi-Fi otherwise; NO = Wi-Fi only. The Mac is told about changes made
    // here, and changes made on the Mac arrive as control messages.
    BOOL _preferUSB;
    // A change made here that the Mac hasn't confirmed yet. Resent every
    // couple of seconds until it echoes the same mode back.
    BOOL _modePending;
    CFAbsoluteTime _lastModeSend;
    NSString *_requestedDisplayMode;

    // Optional lightweight diagnostics overlay (disabled by default)
    BOOL _showStatsOverlay;
    UIView *_overlayView;
    UILabel *_overlayLabel;
    NSString *_hostQualityStr;
    NSString *_hostTxMSStr;
    NSString *_hostCodecStr;
}

- (id)initWithPort:(uint16_t)port usbPort:(uint16_t)usbPort {
    return [self initWithPort:port usbPort:usbPort displayMode:nil];
}

- (id)initWithPort:(uint16_t)port usbPort:(uint16_t)usbPort displayMode:(NSString *)displayMode {
    self = [super init];
    if (self) {
        _wifiPort = port;
        _usbPort = usbPort;
        _requestedDisplayMode = [displayMode copy];

        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSString *saved = [defaults stringForKey:kHostKey];
        _manualHost = (saved.length > 0) ? [saved copy] : nil;
        // An earlier version stored the PIN; it isn't needed any more.
        [defaults removeObjectForKey:@"IPSCode"];

        NSData *key = IPSDataFromHex([defaults stringForKey:kDeviceKeyKey]);
        if (key.length == 32) {
            _deviceKey = [key copy];
            _deviceID = [[defaults stringForKey:kDeviceIDKey] copy];
        }
        if (!_deviceKey || _deviceID.length != 32) {
            // Not paired: start with a fresh identity, so a Mac that still
            // remembers an old one doesn't expect a key we no longer have.
            [_deviceKey release];
            _deviceKey = nil;
            [self newDeviceIdentity];
        }

        // The Wi-Fi client is created once we know an address: either the
        // one entered by hand, or whatever Bonjour finds.
        _usbClient = [[StreamClient alloc] initWithListenPort:usbPort];
        _usbClient.delegate = self;
        _usbClient.deviceID = _deviceID;
        _usbClient.deviceKey = _deviceKey;
        _discovery = [[IPSDiscovery alloc] init];
        _discovery.delegate = self;
        // Try both links until the Mac says which mode it's in.
        _preferUSB = YES;
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_displayLink invalidate];
    [_wifiClient stop];
    [_usbClient stop];
    [_wifiClient release];
    [_usbClient release];
    [_discovery stop];
    [_discovery release];
    [_host release];
    [_manualHost release];
    [_discoveredHost release];
    [_code release];
    [_deviceID release];
    [_deviceKey release];
    _impostorAlert.delegate = nil;
    [_impostorAlert release];
    [_authMessage release];
    _codeAlert.delegate = nil;
    [_codeAlert release];
    [_panel release];
    [_requestedDisplayMode release];
    [_overlayView release];
    [_overlayLabel release];
    [_hostQualityStr release];
    [_hostTxMSStr release];
    [_hostCodecStr release];
    [_glCanvas teardown];
    [_glCanvas release];
    [super dealloc];
}

- (void)loadView {
    IPSNativeTouchView *root = [[IPSNativeTouchView alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    root.touchSink = self;
    root.multipleTouchEnabled = YES;
    root.opaque = YES;
    root.backgroundColor = [UIColor colorWithRed:0.102 green:0.094 blue:0.086 alpha:1.0];
    self.view = root;
    [root release];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    CGRect bounds = self.view.bounds;

    // Resident OpenGL ES 2.0 BGRA GPU canvas (zero 12.5MB full-frame texture re-uploads on Retina tiles)
    _glCanvas = [[IPSGLCanvas alloc] initWithFrame:bounds];
    _glCanvas.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _glCanvas.userInteractionEnabled = NO;
    [_glCanvas setupGL];
    [self.view addSubview:_glCanvas];

    _cursorLayer = [[CALayer alloc] init];
    _cursorLayer.anchorPoint = CGPointZero;          // positioned by its top-left corner
    _cursorLayer.contentsScale = [[UIScreen mainScreen] scale];
    _cursorLayer.contentsGravity = kCAGravityResize;
    _cursorLayer.hidden = YES;
    _cursorX = _cursorY = -1;                         // no position yet
    [self.view.layer addSublayer:_cursorLayer];

    _statusLabel = [[UILabel alloc] initWithFrame:bounds];
    _statusLabel.backgroundColor = [UIColor clearColor];
    _statusLabel.textColor = [UIColor colorWithRed:0.980 green:0.973 blue:0.949 alpha:0.86];
    _statusLabel.textAlignment = UITextAlignmentCenter;
    _statusLabel.font = [UIFont fontWithName:@"Baskerville" size:20] ?: [UIFont systemFontOfSize:18];
    _statusLabel.text = _manualHost ? @"Connecting to your Mac…" : @"Looking for your Mac…";
    [self.view addSubview:_statusLabel];

    // Lightweight diagnostics overlay (hidden & disabled by default for zero overhead)
    _overlayView = [[UIView alloc] initWithFrame:CGRectMake(bounds.size.width - 370, 14, 356, 28)];
    _overlayView.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    _overlayView.backgroundColor = [UIColor colorWithRed:0.102 green:0.094 blue:0.086 alpha:0.78];
    _overlayView.layer.cornerRadius = 10.0;
    _overlayView.layer.borderWidth = 1.0;
    _overlayView.layer.borderColor = [UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:0.55].CGColor;
    _overlayView.userInteractionEnabled = NO;
    _overlayView.hidden = YES;
    _overlayLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 0, 336, 28)];
    _overlayLabel.backgroundColor = [UIColor clearColor];
    _overlayLabel.font = [UIFont fontWithName:@"Menlo-Regular" size:10.5] ?: [UIFont systemFontOfSize:10.5];
    _overlayLabel.textColor = [UIColor colorWithRed:0.980 green:0.973 blue:0.949 alpha:0.96];
    _overlayLabel.adjustsFontSizeToFitWidth = YES;
    _overlayLabel.minimumScaleFactor = 0.7;
    [_overlayView addSubview:_overlayLabel];
    [self.view addSubview:_overlayView];

    // Settings panel that slides in from the right edge.
    _panel = [[IPSSettingsPanel alloc] initWithHost:_manualHost];
    _panel.delegate = self;
    [_panel presentInView:self.view];
    [_panel setUSBSelected:_preferUSB];
    if (_requestedDisplayMode) [_panel setDisplayModeSelected:_requestedDisplayMode];

    if (_manualHost) [self useWiFiHost:_manualHost];
    [_usbClient start];

    if (_requestedDisplayMode.length > 0) {
        _statusLabel.text = [NSString stringWithFormat:@"Activating %@ Display on MacBook…",
                             [_requestedDisplayMode isEqualToString:@"mirror"] ? @"Mirrored" : @"Extended"];
        [[IPSHubClient shared] post:@"/api/v1/display/start"
                               json:[NSDictionary dictionaryWithObject:_requestedDisplayMode forKey:@"mode"]
                         completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *err) {
            (void)raw;
            if (!_hasFirstFrame && (status != 200 || ![[json objectForKey:@"ok"] boolValue])) {
                NSString *msg = [json objectForKey:@"error"] ?: err.localizedDescription ?: @"Unable to start host display service";
                _statusLabel.hidden = NO;
                _statusLabel.text = [NSString stringWithFormat:@"Display error: %@", msg];
            }
        }];
    }
    [[IPSHubClient shared] get:@"/api/v1/display/status" completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *err) {
        (void)raw; (void)err;
        if (status == 200 && [json isKindOfClass:[NSDictionary class]]) {
            NSString *prof = [json objectForKey:@"profile"];
            if ([prof isKindOfClass:[NSString class]]) [_panel setProfileSelected:prof];
            NSNumber *sc = [json objectForKey:@"scale"];
            if ([sc isKindOfClass:[NSNumber class]]) [_panel setScaleSelected:[sc doubleValue]];
            if (!_requestedDisplayMode) {
                NSString *m = [json objectForKey:@"mode"];
                if ([m isKindOfClass:[NSString class]]) [_panel setDisplayModeSelected:m];
            }
            NSNumber *wifiOn = [json objectForKey:@"wifi_enabled"];
            if ([wifiOn isKindOfClass:[NSNumber class]]) {
                BOOL wantUSB = ![wifiOn boolValue];
                _preferUSB = wantUSB;
                [_panel setUSBSelected:wantUSB];
            }
        }
    }];

    // Browse even when an address was entered by hand: it's cheap, and the
    // panel can show what was found in case the typed address is wrong.
    [_discovery start];

    // Give USB a head start before trying Wi-Fi.
    _usbGraceUntil = CFAbsoluteTimeGetCurrent() + 4.0;

    // Tapping the screen while a code is needed brings the popup back.
    UITapGestureRecognizer *tap =
        [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(screenTapped)];
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesBegan = NO;
    tap.delaysTouchesEnded = NO;
    [self.view addGestureRecognizer:tap];
    [tap release];

    _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    // Check on every vsync (60 Hz) so a 40-60 fps stream doesn't skip
    // frames. The real throttle is checking whether the frame changed.
    _displayLink.frameInterval = 1;
    [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];

    _lastStatsUpdate = CFAbsoluteTimeGetCurrent();
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(resetRemoteTouches:)
       name:UIApplicationWillResignActiveNotification object:nil];
}

- (void)tick:(CADisplayLink *)link {
    // In USB mode, use USB once it's delivering frames: far more bandwidth
    // than Wi-Fi. When the cable is pulled we fall back to Wi-Fi on our own.
    //
    // The unused connection MUST be closed: with both open the server sends
    // every frame twice, wasting bandwidth and decode capacity.
    if (_preferUSB) {
        StreamClient *preferred = (_usbClient.framesReceived > 0 && _usbClient.connected)
                                ? _usbClient : _wifiClient;
        if (preferred != _client) {
            _client = preferred;
            _usingUSB = (preferred == _usbClient);

            if (_usingUSB) {
                [_wifiClient stop];
            }

            // Counters are per connection; without a reset on switch, the
            // first sample reads the difference between the two as speed.
            _displayedSequence = 0;
            _lastReceivedCount = 0;
            _lastByteCount = 0;
        }

        // USB dropped; bring Wi-Fi back.
        if (_usingUSB && !_usbClient.connected) {
            _usingUSB = NO;
            _client = _wifiClient;
            if (!_authBlocked) [_wifiClient start];
            _displayedSequence = 0;
            _lastReceivedCount = 0;
            _lastByteCount = 0;
        }
    } else if (_client != _wifiClient || _usingUSB) {
        // Wi-Fi mode. The USB connection is left for the Mac to close once
        // it gets our mode change; closing it here could cut that message off.
        _usingUSB = NO;
        _client = _wifiClient;
        if (!_authBlocked) [_wifiClient start];
        _displayedSequence = 0;
        _lastReceivedCount = 0;
        _lastByteCount = 0;
    }

    // Start Wi-Fi as soon as it's allowed: after USB's head start, or
    // right away in Wi-Fi mode.
    if (_wifiClient && !_wifiClient.running && [self wifiAllowed]) {
        _wifiClient.requestedMode = [self requestedModeForWiFi];
        [_wifiClient start];
        if (!_usingUSB) _client = _wifiClient;
    }

    if (!_usingUSB || !_usbClient.connected || _panel.isOpen) [self resetRemoteTouches:nil];
    [self updateCodePrompt];
    [self applyCursor];

    if (_modePending && CFAbsoluteTimeGetCurrent() - _lastModeSend > 2.0) {
        [self sendModeToMac];
    }

    uint64_t seq = 0;
    NSArray *patches = [_client takePendingPatches:&seq];
    if (patches && patches.count > 0) {
        BOOL uploaded = NO;
        BOOL kfBatchCompleted = NO;
        for (IPSFramePatch *patch in patches) {
            if (patch.isFullFrame) {
                [_glCanvas uploadFullBGRX:patch.bgrxData.bytes width:patch.w height:patch.h];
                uploaded = YES;
            } else if (_client.frameWidth > 0 && _client.frameHeight > 0 && (patch.isKeyframe || _glCanvas.hasValidBaseFrame)) {
                if (patch.isKeyframe) {
                    [_glCanvas configureTextureWidth:_client.frameWidth height:_client.frameHeight];
                }
                if (patch.isSolidColor) {
                    [_glCanvas uploadSolidBGRX:patch.solidBGRX x:patch.x y:patch.y width:patch.w height:patch.h isKeyframe:patch.isKeyframe];
                    uploaded = YES;
                    if (patch.isKeyframe) kfBatchCompleted = YES;
                } else if (patch.bgrxData.length > 0) {
                    [_glCanvas uploadTileBGRX:patch.bgrxData.bytes x:patch.x y:patch.y width:patch.w height:patch.h isKeyframe:patch.isKeyframe];
                    uploaded = YES;
                    if (patch.isKeyframe) kfBatchCompleted = YES;
                }
            }
        }
        if (kfBatchCompleted) {
            [_glCanvas markBaseFrameValid];
        }
        if (uploaded && _glCanvas.hasValidBaseFrame) {
            [_glCanvas renderNow];
            _displayedSequence = seq;
            _drawnFrames++;
            if (!_hasFirstFrame) {
                _hasFirstFrame = YES;
                _statusLabel.hidden = YES;
                [self layoutScreenLayer];
            }
        }
    }

    [self updateStatsIfNeeded];
}

#pragma mark - Cursor overlay

/// Decodes standard base64 (no line breaks). iOS 6 has no built-in API for
/// it; NSData's base64 methods arrived in iOS 7.
static NSData *IPSDataFromBase64(const char *s, size_t len) {
    static int8_t table[256];
    static BOOL ready = NO;
    if (!ready) {
        memset(table, -1, sizeof(table));
        const char *alphabet =
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        for (int i = 0; i < 64; i++) table[(uint8_t)alphabet[i]] = (int8_t)i;
        ready = YES;
    }
    NSMutableData *out = [NSMutableData dataWithCapacity:len * 3 / 4];
    uint32_t acc = 0;
    int bits = 0;
    for (size_t i = 0; i < len; i++) {
        if (s[i] == '=') break;
        int8_t v = table[(uint8_t)s[i]];
        if (v < 0) return nil;
        acc = (acc << 6) | (uint32_t)v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            uint8_t byte = (uint8_t)((acc >> bits) & 0xFF);
            [out appendBytes:&byte length:1];
        }
    }
    return out;
}

static CGImageRef IPSCreateDefaultCursorCGImage(int *outHotX, int *outHotY, int *outW, int *outH) {
    CGFloat w = 32.0, h = 32.0;
    if (outHotX) *outHotX = 4;
    if (outHotY) *outHotY = 3;
    if (outW) *outW = 32;
    if (outH) *outH = 32;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(w, h), NO, 1.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) {
        UIGraphicsEndImageContext();
        return NULL;
    }
    CGContextMoveToPoint(ctx, 4.0, 3.0);
    CGContextAddLineToPoint(ctx, 4.0, 26.0);
    CGContextAddLineToPoint(ctx, 10.5, 20.5);
    CGContextAddLineToPoint(ctx, 15.0, 29.0);
    CGContextAddLineToPoint(ctx, 18.0, 27.5);
    CGContextAddLineToPoint(ctx, 13.5, 19.0);
    CGContextAddLineToPoint(ctx, 21.5, 19.0);
    CGContextClosePath(ctx);
    CGContextSetRGBFillColor(ctx, 0.10, 0.09, 0.08, 1.0);
    CGContextSetRGBStrokeColor(ctx, 0.98, 0.97, 0.94, 1.0);
    CGContextSetLineWidth(ctx, 2.0);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGContextDrawPath(ctx, kCGPathFillStroke);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img ? CGImageRetain(img.CGImage) : NULL;
}

/// "cursor=<x>,<y>", "cursor=off" or "cursorimg=<hx>,<hy>,<w>,<h>,<base64 png>".
/// Only stores state; `applyCursor` moves the layer once per screen refresh (60 Hz),
/// AND triggers immediate GPU layer update on packet arrival for sub-frame hover latency.
- (void)handleCursorMessage:(NSString *)message {
    const char *c = [message UTF8String];

    if (strcmp(c, "cursor=off") == 0) {
        _cursorOverlay = NO;
        _cursorX = -1;
        _cursorY = -1;
        _cursorMoved = YES;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _cursorLayer.hidden = YES;
        [CATransaction commit];
        return;
    }

    int x, y;
    if (sscanf(c, "cursor=%d,%d", &x, &y) == 2) {
        _cursorX = x;
        _cursorY = y;
        if (!_cursorLayer.contents && x >= 0 && y >= 0) {
            int hx = 4, hy = 3, cw = 32, ch = 32;
            CGImageRef fallback = IPSCreateDefaultCursorCGImage(&hx, &hy, &cw, &ch);
            if (fallback) {
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                _cursorLayer.contents = (id)fallback;
                [CATransaction commit];
                CGImageRelease(fallback);
                _cursorHotX = hx; _cursorHotY = hy;
                _cursorPixelsW = cw; _cursorPixelsH = ch;
            }
        }
        _cursorOverlay = YES;
        _cursorMoved = YES;
        [self applyCursor];
        return;
    }

    int hx, hy, w, h, consumed = 0;
    if (sscanf(c, "cursorimg=%d,%d,%d,%d,%n", &hx, &hy, &w, &h, &consumed) == 4
        && consumed > 0 && w > 0 && h > 0 && w <= 256 && h <= 256) {
        const char *b64 = c + consumed;
        NSData *png = IPSDataFromBase64(b64, strlen(b64));
        UIImage *image = png ? [UIImage imageWithData:png] : nil;
        if (!image) return;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        _cursorLayer.contents = (id)image.CGImage;
        [CATransaction commit];
        _cursorHotX = hx; _cursorHotY = hy;
        _cursorPixelsW = w; _cursorPixelsH = h;
        _cursorOverlay = YES;
        _cursorMoved = YES;
        [self applyCursor];
    }
}

/// Puts the cursor layer where the Mac's pointer is. The picture's on-screen
/// rectangle is `_screenLayer.frame`, and the cursor image is sized in
/// stream pixels, so one scale factor maps both.
- (void)applyCursor {
    if (!_cursorOverlay || !_cursorMoved) return;
    _cursorMoved = NO;

    NSUInteger fw = _client.frameWidth;
    if (fw == 0 || !_hasFirstFrame) return;

    BOOL visible = (_cursorX >= 0 && _cursorY >= 0);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _cursorLayer.hidden = !visible;
    if (visible) {
        CGRect picture = _glCanvas.videoRectInPoints;
        CGFloat scale = picture.size.width / (CGFloat)fw;
        CGFloat px = picture.origin.x + (_cursorX / 10000.0) * picture.size.width;
        CGFloat py = picture.origin.y + (_cursorY / 10000.0) * picture.size.height;
        _cursorLayer.bounds = CGRectMake(0, 0, _cursorPixelsW * scale, _cursorPixelsH * scale);
        _cursorLayer.position = CGPointMake(px - _cursorHotX * scale, py - _cursorHotY * scale);
    }
    [CATransaction commit];
}

- (void)layoutScreenLayer {
    _glCanvas.frame = self.view.bounds;
    [_glCanvas setNeedsLayout];
    _cursorMoved = YES;
}

- (void)updateStatsIfNeeded {
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    CFAbsoluteTime elapsed = now - _lastStatsUpdate;
    if (elapsed < 1.0) return;

    NSUInteger received = _client.framesReceived;
    uint64_t bytes = _client.bytesReceived;
    // Counters reset when the connection changes and can be smaller than
    // the previous value; unsigned subtraction would wrap to a huge number.
    NSUInteger frameDelta = (received >= _lastReceivedCount)
                          ? (received - _lastReceivedCount) : received;
    double netFPS = frameDelta / elapsed;
    double drawFPS = _drawnFrames / elapsed;
    // Mbit/s: tells whether the bottleneck is decode or bandwidth.
    uint64_t byteDelta = (bytes >= _lastByteCount) ? (bytes - _lastByteCount) : bytes;
    double mbps = ((double)byteDelta * 8.0) / elapsed / 1e6;

    // Stats live in the panel only; the overlay strip was removed because
    // it covered the picture.
    // What's actually carrying frames, not just what's selected: if USB is
    // selected but the cable isn't attached, say so.
    NSString *link;
    if (_usingUSB)                link = @"USB";
    else if (_authBlocked)        link = @"Code needed";
    else if (!_client.connected)  link = @"Connecting…";
    else if (_preferUSB)          link = @"Wi-Fi · no cable";
    else                          link = @"Wi-Fi";

    [_panel updateConnection:link
                     drawFPS:drawFPS
                      netFPS:netFPS
                    decodeMS:_client.averageDecodeMS
                        mbps:mbps
                     dropped:_client.framesDropped
                   frameSize:CGSizeMake(_client.frameWidth, _client.frameHeight)
                       codec:_hostCodecStr ?: @"JPEG"];

    if (_showStatsOverlay) {
        _overlayLabel.text = [NSString stringWithFormat:@"%@ | %lux%lu Q%@ | RX %.0f | Draw %.0f FPS | Dec %.0fms | %@ | Drop %lu | TX %@ms",
                              link,
                              (unsigned long)_client.frameWidth,
                              (unsigned long)_client.frameHeight,
                              _hostQualityStr ?: @"--",
                              netFPS,
                              drawFPS,
                              _client.averageDecodeMS,
                              _hostCodecStr ?: @"JPEG",
                              (unsigned long)_client.framesDropped,
                              _hostTxMSStr ?: @"--"];
    }

    if (_client && _client.connected) {
        if (!_glCanvas.hasValidBaseFrame || !_client.hasBaseFrame) {
            [_client sendControl:@"req_sync"];
        } else {
            [_client sendControl:[NSString stringWithFormat:@"ack=%llu,%.1f,%.1f",
                                  (unsigned long long)_displayedSequence,
                                  _client.averageDecodeMS,
                                  drawFPS]];
        }
    }

    _drawnFrames = 0;
    _lastReceivedCount = received;
    _lastByteCount = bytes;
    _lastStatsUpdate = now;
}

#pragma mark - Wi-Fi address

/// Points the Wi-Fi client at a new address. USB doesn't depend on the
/// address, so it's left alone.
- (void)useWiFiHost:(NSString *)host {
    if (_wifiClient && [host isEqualToString:_host]) return;

    [_host release];
    _host = [host copy];
    [self rebuildWiFiClient];
}

/// Recreates the Wi-Fi client for the current address and code.
- (void)rebuildWiFiClient {
    if (!_host) return;

    [_wifiClient stop];
    [_wifiClient release];
    _wifiClient = [[StreamClient alloc] initWithHost:_host port:_wifiPort];
    _wifiClient.deviceID = _deviceID;
    _wifiClient.deviceKey = _deviceKey;
    _wifiClient.pin = _code;
    _wifiClient.delegate = self;

    // Don't start Wi-Fi while USB is carrying the stream (the server would
    // send every frame twice) or while USB still has its head start.
    // tick: starts it once it's allowed.
    if ([self wifiAllowed]) {
        _wifiClient.requestedMode = [self requestedModeForWiFi];
        [_wifiClient start];
        _client = _wifiClient;
        _displayedSequence = 0;
        _lastReceivedCount = 0;
        _lastByteCount = 0;
    }
}

- (void)discovery:(IPSDiscovery *)discovery didFindHost:(NSString *)host name:(NSString *)name {
    [_discoveredHost release];
    _discoveredHost = [host copy];
    [_panel setDiscoveredHost:host name:name];

    // An address typed by hand wins over discovery.
    if (!_manualHost) [self useWiFiHost:host];
}

#pragma mark - Settings panel

/// An empty address switches back to automatic discovery.
- (void)settingsPanelDidChangeHost:(NSString *)host {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [_manualHost release];

    if (host.length > 0) {
        _manualHost = [host copy];
        [defaults setObject:host forKey:kHostKey];
        [self useWiFiHost:host];
    } else {
        _manualHost = nil;
        [defaults removeObjectForKey:kHostKey];
        if (_discoveredHost) [self useWiFiHost:_discoveredHost];
    }
    // iOS 6 doesn't always flush defaults before the app is killed.
    [defaults synchronize];
}

/// Whether the Wi-Fi client may run right now.
- (BOOL)wifiAllowed {
    if (_authBlocked || _usingUSB) return NO;
    if (!_preferUSB) return YES;
    return CFAbsoluteTimeGetCurrent() >= _usbGraceUntil;
}

/// An unpaired iPad asks for USB in its Wi-Fi request, so it can get onto
/// the cable without a code; so does one where USB was just picked here.
/// Otherwise nothing is requested and the Mac's own setting stands.
- (NSString *)requestedModeForWiFi {
    if (_preferUSB && (_modePending || !_deviceKey)) return @"usb";
    return nil;
}

/// Pairs over Wi-Fi with a PIN typed by the user. The PIN stays in memory
/// only until the Mac hands over a device key.
- (void)applyCode:(NSString *)code {
    // The Mac asked for a PIN although we have a key: it forgot us. Drop the
    // key so the handshake takes the pairing path.
    if (_deviceKey) [self forgetPairing];

    [_code release];
    _code = (code.length > 0) ? [code copy] : nil;
    _authBlocked = NO;
    [self rebuildWiFiClient];
}

/// A fresh random identity for this iPad.
- (void)newDeviceIdentity {
    [_deviceID release];
    _deviceID = [IPSRandomHex(16) copy];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:_deviceID forKey:kDeviceIDKey];
    [defaults synchronize];
}

/// Forgets the device key; the next connection pairs again.
- (void)forgetPairing {
    [_deviceKey release];
    _deviceKey = nil;
    [self newDeviceIdentity];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults removeObjectForKey:kDeviceKeyKey];
    [defaults synchronize];
    _usbClient.deviceID = _deviceID;
    _usbClient.deviceKey = nil;
}

/// The Mac paired us (over USB, or after the PIN) and sent our key.
- (void)streamClient:(StreamClient *)client didReceiveDeviceKey:(NSString *)keyHex {
    NSData *key = IPSDataFromHex(keyHex);
    if (key.length != 32) return;

    [_deviceKey release];
    _deviceKey = [key copy];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:keyHex forKey:kDeviceKeyKey];
    [defaults setObject:_deviceID forKey:kDeviceIDKey];
    [defaults synchronize];

    // The PIN has done its job.
    [_code release];
    _code = nil;
    _authBlocked = NO;
    _usbClient.deviceKey = _deviceKey;
    _wifiClient.deviceKey = _deviceKey;
    _wifiClient.pin = nil;
}

- (void)settingsPanelDidSelectUSB:(BOOL)usb {
    if (usb == _preferUSB) return;
    _preferUSB = usb;
    _modePending = YES;
    if (usb) {
        // Give the cable a moment, and let a blocked Wi-Fi retry once so it
        // can carry the USB request to a Mac that's in Wi-Fi mode.
        _usbGraceUntil = CFAbsoluteTimeGetCurrent() + 5.0;
        _authBlocked = NO;
    }
    // Tell the Mac before switching, while the current link is still up.
    [self sendModeToMac];
}

#pragma mark - Pairing

/// The Mac refused the Wi-Fi stream: no code, a wrong one, or too many
/// wrong tries. Stop retrying (retrying a bad code counts as guessing and
/// would lock this iPad out) and let updateCodePrompt decide whether to ask.
- (void)handleAuthProblem:(NSString *)message {
    // If this request asked the Mac to switch to USB, the Mac is opening the
    // tunnel now; give the cable a few more seconds before asking for a code,
    // or the popup would flash up and vanish a second later.
    if ([_wifiClient.requestedMode isEqualToString:@"usb"]) {
        _usbGraceUntil = CFAbsoluteTimeGetCurrent() + 4.0;
    }

    _authBlocked = YES;
    [_wifiClient stop];
    [_authMessage release];
    _authMessage = [message copy];
    _codePromptDismissed = NO;

    // Not a question of a code: whatever answered didn't prove it's the Mac
    // we paired with. Don't offer the PIN here; an impostor could work it out
    // from our answer.
    if ([message isEqualToString:@"auth=impostor"]) {
        [self showImpostorAlert];
    }
}

- (void)showImpostorAlert {
    if (_impostorAlert) return;
    _impostorAlert = [[UIAlertView alloc]
        initWithTitle:@"Can't verify your Mac"
              message:[NSString stringWithFormat:
                       @"The Mac at %@ couldn't prove it's the one this iPad is paired with. "
                       @"Something on the network may be pretending to be it.\n\n"
                       @"Connect the USB cable to pair again safely.", _host]
             delegate:self
    cancelButtonTitle:@"OK"
    otherButtonTitles:@"Forget pairing", nil];
    [_impostorAlert show];
}

/// Shows the code popup only when Wi-Fi really is the only way in: nothing
/// on USB, and in USB mode not before the cable had its chance. Takes it
/// down again if USB comes up meanwhile.
- (void)updateCodePrompt {
    if (_usingUSB || _usbClient.connected) {
        if (_codeAlert) [self dismissCodeAlert];
        return;
    }
    if (!_authBlocked) return;

    [_glCanvas clearToBackground];
    _hasFirstFrame = NO;
    _cursorLayer.hidden = YES;
    _statusLabel.hidden = NO;
    _statusLabel.text = @"Tap to enter the pairing code shown on your Mac.";

    if ([_authMessage isEqualToString:@"auth=impostor"]) {
        _statusLabel.text = @"Couldn't verify your Mac. Connect the USB cable to pair again.";
        return;
    }

    BOOL cableHadItsChance = !_preferUSB || CFAbsoluteTimeGetCurrent() >= _usbGraceUntil;
    if (!_codeAlert && !_codePromptDismissed && cableHadItsChance) {
        [self showCodeAlert];
    }
}

- (void)resetRemoteTouches:(NSNotification *)note {
    StreamClient *active = _usingUSB ? _usbClient : _wifiClient;
    for (int i=0;i<10;i++) {
        if (!_touchSlots[i]) continue;
        if (active.connected)
            [active sendControl:[NSString stringWithFormat:@"mt=up,%d,0,0",i]];
        _touchSlots[i]=nil;
    }
}
- (void)forwardTouches:(NSSet *)touches phase:(NSString *)phase {
    StreamClient *active = _usingUSB ? _usbClient : _wifiClient;
    if (!active.connected || _panel.isOpen || !_hasFirstFrame) {
        [self resetRemoteTouches:nil]; return;
    }
    CGRect r = _glCanvas.videoRectInPoints;
    if (r.size.width <= 0 || r.size.height <= 0) return;
    BOOL down=[phase isEqualToString:@"down"], up=[phase isEqualToString:@"up"];
    for (UITouch *t in touches) {
        CGPoint p=[t locationInView:self.view];
        int slot=-1;
        for (int i=0;i<10;i++) if (_touchSlots[i]==t) { slot=i; break; }
        if (down) {
            if (slot>=0 || !CGRectContainsPoint(r,p)) continue;
            for (int i=0;i<10;i++) if (!_touchSlots[i]) { slot=i; break; }
            if (slot<0) continue;
            _touchSlots[slot]=t;
        }
        if (slot<0) continue;
        double x=MAX(0.0,MIN(1.0,(p.x-r.origin.x)/r.size.width));
        double y=MAX(0.0,MIN(1.0,(p.y-r.origin.y)/r.size.height));
        [active sendControl:[NSString stringWithFormat:@"mt=%@,%d,%d,%d",phase,slot,(int)(x*10000),(int)(y*10000)]];
        if (up) _touchSlots[slot]=nil;
    }
}

- (void)screenTapped {
    if (!_authBlocked || _usingUSB) return;
    if ([_authMessage isEqualToString:@"auth=impostor"]) [self showImpostorAlert];
    else if (!_codeAlert) [self showCodeAlert];
}

- (void)showCodeAlert {
    NSString *message;
    if ([_authMessage isEqualToString:@"auth=locked"]) {
        message = @"Too many wrong codes. Wait a minute, then try again.";
    } else if ([_authMessage isEqualToString:@"auth=wrong"]) {
        message = @"That code didn't match. Enter the code shown in iPadScreen on your Mac.";
    } else if ([_authMessage isEqualToString:@"auth=forgotten"]) {
        message = @"Your Mac no longer recognizes this iPad. If you didn't reset pairing on "
                  @"the Mac, something may be pretending to be it: connect the USB cable "
                  @"instead of entering the code.";
    } else {
        message = @"Enter the code shown in iPadScreen on your Mac. "
                  @"With a USB cable attached, no code is needed.";
    }

    _codeAlert = [[UIAlertView alloc] initWithTitle:@"Pairing code"
                                            message:message
                                           delegate:self
                                  cancelButtonTitle:@"Cancel"
                                  otherButtonTitles:@"Connect", nil];
    _codeAlert.alertViewStyle = UIAlertViewStylePlainTextInput;
    UITextField *field = [_codeAlert textFieldAtIndex:0];
    field.keyboardType = UIKeyboardTypeNumberPad;
    field.placeholder = @"4 digits";
    field.textAlignment = UITextAlignmentCenter;
    field.delegate = self;
    [_codeAlert show];
}

- (void)dismissCodeAlert {
    _codeAlert.delegate = nil;
    [_codeAlert dismissWithClickedButtonIndex:0 animated:YES];
    [_codeAlert release];
    _codeAlert = nil;
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)index {
    if (alertView == _impostorAlert) {
        [_impostorAlert release];
        _impostorAlert = nil;
        if (index != alertView.cancelButtonIndex) {
            // Start over: the next Wi-Fi connection asks for the PIN.
            [self forgetPairing];
            [_authMessage release];
            _authMessage = nil;
            _authBlocked = NO;
            [self rebuildWiFiClient];
        }
        return;
    }
    if (alertView != _codeAlert) return;
    NSString *code = [alertView textFieldAtIndex:0].text;
    [_codeAlert release];
    _codeAlert = nil;

    if (index == alertView.cancelButtonIndex) {
        _codePromptDismissed = YES;
        return;
    }
    [self applyCode:code];
}

/// Connect stays disabled until four digits are in.
- (BOOL)alertViewShouldEnableFirstOtherButton:(UIAlertView *)alertView {
    if (alertView != _codeAlert) return YES;
    return [alertView textFieldAtIndex:0].text.length == 4;
}

/// Digits only, at most four. The code goes into the request line, so
/// nothing else may get through.
- (BOOL)textField:(UITextField *)field shouldChangeCharactersInRange:(NSRange)range
        replacementString:(NSString *)string {
    NSCharacterSet *nonDigits = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
    if ([string rangeOfCharacterFromSet:nonDigits].location != NSNotFound) return NO;
    return field.text.length - range.length + string.length <= 4;
}

#pragma mark - Link mode

/// Sends our link mode to the Mac over every connection that's up. Sending
/// on both is harmless: the Mac ignores a mode it's already in.
- (void)sendModeToMac {
    NSString *message = _preferUSB ? @"mode=usb" : @"mode=wifi";
    if (_usbClient.connected) [_usbClient sendControl:message];
    if (_wifiClient.connected) [_wifiClient sendControl:message];
    _lastModeSend = CFAbsoluteTimeGetCurrent();
}

- (void)streamClient:(StreamClient *)client didReceiveControl:(NSString *)message {
    if ([message hasPrefix:@"auth="]) {
        [self handleAuthProblem:message];
        return;
    }
    if ([message hasPrefix:@"cursor"]) {
        [self handleCursorMessage:message];
        return;
    }
    if ([message hasPrefix:@"stats="]) {
        NSArray *p = [[message substringFromIndex:6] componentsSeparatedByString:@","];
        if (p.count >= 8) {
            [_hostTxMSStr release];
            _hostTxMSStr = [[p objectAtIndex:0] copy];
            [_hostQualityStr release];
            _hostQualityStr = [[p objectAtIndex:4] copy];
            if (p.count >= 9) {
                [_hostCodecStr release];
                _hostCodecStr = [[p objectAtIndex:8] copy];
            }
            NSString *summary = [NSString stringWithFormat:@"Host: %@ms TX · Q=%@ · %@ · %@",
                                 _hostTxMSStr, _hostQualityStr,
                                 [p objectAtIndex:7], _hostCodecStr ?: [p objectAtIndex:6]];
            [_panel updateHostTelemetry:summary];
        }
        return;
    }
    if (![message hasPrefix:@"mode="]) return;
    BOOL usb = [message isEqualToString:@"mode=usb"];

    if (_modePending) {
        // We changed the mode here. Either the Mac has caught up, or it
        // hasn't seen our change yet and needs to hear it again.
        if (usb == _preferUSB) _modePending = NO;
        else [self sendModeToMac];
        return;
    }

    // The mode was changed on the Mac (or this is the Mac telling us its
    // mode on connect): follow it, and show it in the panel.
    if (usb && !_preferUSB) _usbGraceUntil = CFAbsoluteTimeGetCurrent() + 5.0;
    _preferUSB = usb;
    [_panel setUSBSelected:usb];
}

- (void)settingsPanelDidRequestReconnect {
    _authBlocked = NO;
    [_wifiClient stop];
    // While USB carries the stream, Wi-Fi stays off; tick: brings it back
    // if the cable goes away.
    if ([self wifiAllowed]) {
        _wifiClient.requestedMode = [self requestedModeForWiFi];
        [_wifiClient start];
    }
    _statusLabel.hidden = NO;
    _statusLabel.text = _wifiClient ? @"Reconnecting…" : @"Looking for your Mac…";
}

- (void)settingsPanelDidSelectProfile:(NSString *)profile {
    NSString *msg = [NSString stringWithFormat:@"profile=%@", profile];
    if (_usbClient.connected) [_usbClient sendControl:msg];
    if (_wifiClient.connected) [_wifiClient sendControl:msg];
    [[IPSHubClient shared] post:@"/api/v1/display/profile"
                           json:[NSDictionary dictionaryWithObject:profile forKey:@"profile"]
                     completion:nil];
}

- (void)settingsPanelDidSelectDisplayMode:(NSString *)displayMode {
    [_requestedDisplayMode release];
    _requestedDisplayMode = [displayMode copy];
    _statusLabel.hidden = NO;
    _statusLabel.text = [NSString stringWithFormat:@"Switching MacBook to %@ mode…", displayMode];
    [[IPSHubClient shared] post:@"/api/v1/display/mode"
                           json:[NSDictionary dictionaryWithObject:displayMode forKey:@"mode"]
                     completion:nil];
}

- (void)settingsPanelDidToggleAdaptive:(BOOL)adaptive {
    NSString *msg = adaptive ? @"adaptive=1" : @"adaptive=0";
    if (_usbClient.connected) [_usbClient sendControl:msg];
    if (_wifiClient.connected) [_wifiClient sendControl:msg];
}

- (void)settingsPanelDidToggleOverlayStats:(BOOL)enabled {
    _showStatsOverlay = enabled;
    _overlayView.hidden = !enabled;
}

- (void)settingsPanelDidSelectScale:(double)scale {
    [[IPSHubClient shared] post:@"/api/v1/display/scale"
                           json:[NSDictionary dictionaryWithObject:[NSNumber numberWithDouble:scale] forKey:@"scale"]
                     completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *err) {
        (void)raw;
        if (status == 200 && [[json objectForKey:@"ok"] boolValue]) {
            [_panel setScaleSelected:scale];
            NSString *msg = [NSString stringWithFormat:@"scale=%.2f", scale];
            if (_usbClient.connected) [_usbClient sendControl:msg];
            if (_wifiClient.connected) [_wifiClient sendControl:msg];
        } else {
            NSString *msg = [json objectForKey:@"error"] ?: err.localizedDescription ?: @"Requested scaling is not supported.";
            [_panel setScaleFeedback:msg isError:YES];
            UIAlertView *alert = [[[UIAlertView alloc] initWithTitle:@"Scaling Limitation"
                                                             message:msg
                                                            delegate:nil
                                                   cancelButtonTitle:@"OK"
                                                   otherButtonTitles:nil] autorelease];
            [alert show];
            [[IPSHubClient shared] get:@"/api/v1/display/status" completion:^(NSInteger st2, NSDictionary *j2, NSData *r2, NSError *e2) {
                (void)r2; (void)e2;
                if (st2 == 200 && [j2 isKindOfClass:[NSDictionary class]]) {
                    NSNumber *curSc = [j2 objectForKey:@"scale"];
                    if ([curSc isKindOfClass:[NSNumber class]]) [_panel setScaleSelected:[curSc doubleValue]];
                }
            }];
        }
    }];
}

- (void)settingsPanelDidRequestStopDisplay {
    [self settingsPanelDidRequestLauncher];
}

- (void)settingsPanelDidRequestLauncher {
    // Release stream resources immediately even if host/network froze so workspace return never stalls
    [self resetRemoteTouches:nil];
    if (_displayLink) {
        _displayLink.paused = YES;
        [_displayLink invalidate];
        _displayLink = nil;
    }
    [_usbClient stop];
    [_wifiClient stop];
    [_discovery stop];
    [[IPSHubClient shared] post:@"/api/v1/display/stop" json:[NSDictionary dictionary] completion:nil];
    if (self.navigationController) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (void)didMoveToParentViewController:(UIViewController *)parent {
    [super didMoveToParentViewController:parent];
    if (!parent) {
        [self resetRemoteTouches:nil];
        [[IPSHubClient shared] post:@"/api/v1/display/stop" json:[NSDictionary dictionary] completion:nil];
        [_displayLink invalidate];
        _displayLink = nil;
        [_usbClient stop];
        [_wifiClient stop];
        [_discovery stop];
        [_glCanvas teardown];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.navigationController) {
        [self.navigationController setNavigationBarHidden:YES animated:animated];
    }
    if (_usbClient && !_usbClient.running) [_usbClient start];
    if (_displayLink) _displayLink.paused = NO;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self resetRemoteTouches:nil];
    if (_displayLink) _displayLink.paused = YES;
    [_usbClient stop];
    [_wifiClient stop];
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)o {
    (void)o;
    return YES;
}

- (NSUInteger)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self layoutScreenLayer];
    _statusLabel.frame = self.view.bounds;
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

@end
