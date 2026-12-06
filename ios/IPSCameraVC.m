#import "IPSCameraVC.h"
#import "IPSHubClient.h"
#import "RoyalTheme.h"
#import "RoyalIcon.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>

@interface IPSCameraVC () <AVCaptureVideoDataOutputSampleBufferDelegate>
@end

@implementation IPSCameraVC {
    AVCaptureSession *_session;
    AVCaptureVideoPreviewLayer *_preview;
    AVCaptureStillImageOutput *_stillOutput;
    UIView *_previewHost;
    RoyalGlassView *_statusPill;
    UILabel *_statusLbl;
    RoyalGlassView *_bottomBar;
    RoyalButton *_streamBtn;
    RoyalButton *_scanBtn;
    RoyalButton *_flipBtn;
    BOOL _streaming;
    BOOL _usingFront;
    CFAbsoluteTime _lastFrameSent;
    dispatch_queue_t _camQueue;
}

- (void)dealloc {
    AVCaptureSession *sess = _session;
    _session = nil;
    if (sess && _camQueue) {
        dispatch_sync(_camQueue, ^{ if (sess.running) [sess stopRunning]; });
    }
    [sess release];
    [_stillOutput release];
    if (_camQueue) dispatch_release(_camQueue);
    [_previewHost release];
    [_statusPill release];
    [_statusLbl release];
    [_bottomBar release];
    [_streamBtn release];
    [_scanBtn release];
    [_flipBtn release];
    [super dealloc];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Camera";
    self.view.backgroundColor = [RoyalTheme bgEspresso];
    _camQueue = dispatch_queue_create("com.shuraim.link.cam", DISPATCH_QUEUE_SERIAL);

    // Full-bleed live viewfinder (never blurred over preview)
    _previewHost = [[UIView alloc] initWithFrame:self.view.bounds];
    _previewHost.backgroundColor = [RoyalTheme bgEspresso];
    _previewHost.clipsToBounds = YES;
    [self.view addSubview:_previewHost];

    // Floating top glass status strip
    _statusPill = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleEspresso];
    _statusPill.cornerRadius = 16.0;
    [self.view addSubview:_statusPill];

    _statusLbl = [[RoyalTheme labelWithFrame:CGRectZero font:[RoyalTheme fontUISemibold:12.5] color:[RoyalTheme textOnDark]] retain];
    _statusLbl.textAlignment = UITextAlignmentCenter;
    _statusLbl.adjustsFontSizeToFitWidth = YES;
    _statusLbl.minimumScaleFactor = 0.72;
    _statusLbl.text = @"Camera Ready · Unobstructed Viewfinder";
    [_statusPill addSubview:_statusLbl];

    // Floating bottom glass control bar (dock auto-hides in Camera)
    _bottomBar = [[RoyalGlassView alloc] initWithFrame:CGRectZero style:RoyalGlassStyleDock];
    _bottomBar.cornerRadius = 22.0;
    [self.view addSubview:_bottomBar];

    _streamBtn = [[RoyalButton buttonWithTitle:@"Start Webcam" icon:RoyalIconCamera style:RoyalButtonStylePrimaryGold frame:CGRectZero] retain];
    [_streamBtn addTarget:self action:@selector(toggleStream) forControlEvents:UIControlEventTouchUpInside];
    [_bottomBar addSubview:_streamBtn];

    _scanBtn = [[RoyalButton buttonWithTitle:@"Scan Document" icon:RoyalIconPlus style:RoyalButtonStyleGlass frame:CGRectZero] retain];
    [_scanBtn addTarget:self action:@selector(captureDoc) forControlEvents:UIControlEventTouchUpInside];
    [_bottomBar addSubview:_scanBtn];

    _flipBtn = [[RoyalButton buttonWithTitle:@"Flip Lens" icon:RoyalIconRefresh style:RoyalButtonStyleChampagne frame:CGRectZero] retain];
    [_flipBtn addTarget:self action:@selector(flipCamera) forControlEvents:UIControlEventTouchUpInside];
    [_bottomBar addSubview:_flipBtn];

    [self setupCameraFront:NO];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _streaming = NO;
    [_streamBtn setTitle:@"Start Webcam" forState:UIControlStateNormal];
    [_streamBtn applyRoyalStyle:RoyalButtonStylePrimaryGold];
    [_streamBtn setIcon:RoyalIconCamera];
    AVCaptureSession *sess = _session;
    if (sess && _camQueue) {
        dispatch_async(_camQueue, ^{ if (sess.running) [sess stopRunning]; });
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (_session && !_session.running) {
        dispatch_async(_camQueue, ^{ [_session startRunning]; });
    }
}

- (void)setupCameraFront:(BOOL)front {
    AVCaptureSession *old = _session;
    _session = nil;
    if (old && _camQueue) {
        dispatch_async(_camQueue, ^{ if (old.running) [old stopRunning]; });
        [old release];
    }
    [_preview removeFromSuperlayer];
    _preview = nil;

    AVCaptureDevice *chosen = nil;
    NSArray *devs = [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo];
    AVCaptureDevicePosition want = front ? AVCaptureDevicePositionFront : AVCaptureDevicePositionBack;
    for (AVCaptureDevice *d in devs) {
        if (d.position == want) { chosen = d; break; }
    }
    if (!chosen && devs.count > 0) chosen = [devs objectAtIndex:0];
    if (!chosen) {
        _statusLbl.text = @"Camera hardware unavailable or permission denied.";
        _streamBtn.enabled = NO;
        _scanBtn.enabled = NO;
        return;
    }

    NSError *err = nil;
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:chosen error:&err];
    if (!input) {
        _statusLbl.text = [NSString stringWithFormat:@"Camera error: %@", err.localizedDescription];
        return;
    }

    _session = [[AVCaptureSession alloc] init];
    _session.sessionPreset = AVCaptureSessionPreset640x480;
    if ([_session canAddInput:input]) [_session addInput:input];

    AVCaptureVideoDataOutput *vout = [[AVCaptureVideoDataOutput alloc] init];
    vout.videoSettings = [NSDictionary dictionaryWithObject:[NSNumber numberWithInt:kCVPixelFormatType_32BGRA]
                                                     forKey:(id)kCVPixelBufferPixelFormatTypeKey];
    vout.alwaysDiscardsLateVideoFrames = YES;
    [vout setSampleBufferDelegate:self queue:_camQueue];
    if ([_session canAddOutput:vout]) [_session addOutput:vout];
    [vout release];

    [_stillOutput release];
    _stillOutput = [[AVCaptureStillImageOutput alloc] init];
    _stillOutput.outputSettings = [NSDictionary dictionaryWithObject:AVVideoCodecJPEG forKey:AVVideoCodecKey];
    if ([_session canAddOutput:_stillOutput]) [_session addOutput:_stillOutput];

    _preview = [AVCaptureVideoPreviewLayer layerWithSession:_session];
    _preview.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _preview.frame = _previewHost.bounds;
    [_previewHost.layer addSublayer:_preview];

    AVCaptureSession *sess = _session;
    dispatch_async(_camQueue, ^{ [sess startRunning]; });
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    if (b.size.width <= 0) return;

    _previewHost.frame = b;
    _preview.frame = _previewHost.bounds;

    CGFloat pillW = MIN(460.0, b.size.width - 36.0);
    _statusPill.frame = CGRectMake(floor((b.size.width - pillW) * 0.5), 16.0, pillW, 34.0);
    _statusLbl.frame = CGRectMake(14, 0, pillW - 28, 34.0);

    CGFloat barW = MIN(560.0, b.size.width - 32.0);
    CGFloat barH = 62.0;
    _bottomBar.frame = CGRectMake(floor((b.size.width - barW) * 0.5), b.size.height - barH - 18.0, barW, barH);
    CGFloat bw = floor((barW - 24.0 - 16.0) / 3.0);
    _streamBtn.frame = CGRectMake(12, 10, bw, 42);
    _scanBtn.frame = CGRectMake(12 + bw + 8, 10, bw, 42);
    _flipBtn.frame = CGRectMake(12 + (bw + 8) * 2, 10, bw, 42);
}

- (void)toggleStream {
    _streaming = !_streaming;
    if (_streaming) {
        [_streamBtn setTitle:@"Stop Webcam" forState:UIControlStateNormal];
        [_streamBtn applyRoyalStyle:RoyalButtonStyleDanger];
        [_streamBtn setIcon:RoyalIconClose];
        _statusLbl.text = @"Streaming JPEG frames to MacBook (~8 FPS)…";
    } else {
        [_streamBtn setTitle:@"Start Webcam" forState:UIControlStateNormal];
        [_streamBtn applyRoyalStyle:RoyalButtonStylePrimaryGold];
        [_streamBtn setIcon:RoyalIconCamera];
        _statusLbl.text = @"Webcam stream paused.";
    }
}

- (void)flipCamera {
    _usingFront = !_usingFront;
    [self setupCameraFront:_usingFront];
}

- (void)captureDoc {
    AVCaptureConnection *conn = [_stillOutput connectionWithMediaType:AVMediaTypeVideo];
    if (!conn) return;
    _statusLbl.text = @"Capturing document scan…";
    [_stillOutput captureStillImageAsynchronouslyFromConnection:conn completionHandler:^(CMSampleBufferRef buf, NSError *err) {
        (void)err;
        if (!buf) return;
        NSData *jpeg = [AVCaptureStillImageOutput jpegStillImageNSDataRepresentation:buf];
        if (!jpeg) return;
        NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *docs = [dirs objectAtIndex:0];
        NSString *local = [docs stringByAppendingPathComponent:[NSString stringWithFormat:@"scan_%ld.jpg", (long)time(NULL)]];
        [jpeg writeToFile:local atomically:YES];
        [[IPSHubClient shared] requestMethod:@"POST" path:@"/api/v1/camera/frame?doc=1" headers:[NSDictionary dictionaryWithObject:@"image/jpeg" forKey:@"Content-Type"] body:jpeg completion:^(NSInteger s, NSDictionary *j, NSData *r, NSError *e) {
            (void)r; (void)e;
            [RoyalSoundFeedback playConfirm];
            _statusLbl.text = (s == 200)
                ? [NSString stringWithFormat:@"Saved to MacBook: %@", [j objectForKey:@"rel_path"]]
                : [NSString stringWithFormat:@"Saved locally (%@)", [local lastPathComponent]];
        }];
    }];
}

- (void)captureOutput:(AVCaptureOutput *)captureOutput didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer fromConnection:(AVCaptureConnection *)connection {
    (void)captureOutput; (void)connection;
    if (!_streaming) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - _lastFrameSent < 0.12) return;
    _lastFrameSent = now;

    @autoreleasepool {
        CVImageBufferRef imgBuf = CMSampleBufferGetImageBuffer(sampleBuffer);
        if (!imgBuf) return;
        CVPixelBufferLockBaseAddress(imgBuf, kCVPixelBufferLock_ReadOnly);
        void *base = CVPixelBufferGetBaseAddress(imgBuf);
        size_t w = CVPixelBufferGetWidth(imgBuf);
        size_t h = CVPixelBufferGetHeight(imgBuf);
        size_t stride = CVPixelBufferGetBytesPerRow(imgBuf);
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(base, w, h, 8, stride, cs, kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
        CGImageRef cgImg = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
        if (ctx) CGContextRelease(ctx);
        CGColorSpaceRelease(cs);
        CVPixelBufferUnlockBaseAddress(imgBuf, kCVPixelBufferLock_ReadOnly);

        if (!cgImg) return;
        UIImage *uiImg = [[UIImage alloc] initWithCGImage:cgImg];
        CGImageRelease(cgImg);
        NSData *jpeg = UIImageJPEGRepresentation(uiImg, 0.55);
        [uiImg release];

        if (jpeg) {
            [[IPSHubClient shared] requestMethod:@"POST" path:@"/api/v1/camera/frame" headers:[NSDictionary dictionaryWithObject:@"image/jpeg" forKey:@"Content-Type"] body:jpeg completion:nil];
        }
    }
}

@end
