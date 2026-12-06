#import "StreamClient.h"
#import "TurboDecoder.h"
#import "IPSCrypto.h"
#import "IPSLZ4.h"
#import <sys/socket.h>
#import <netinet/in.h>
#import <netinet/tcp.h>
#import <arpa/inet.h>
#import <netdb.h>
#import <unistd.h>
#import <fcntl.h>
#import <errno.h>
#import <zlib.h>
#import <mach/mach_time.h>

@implementation IPSFramePatch
@synthesize sequence = _sequence, isFullFrame = _isFullFrame, isKeyframe = _isKeyframe, isSolidColor = _isSolidColor, solidBGRX = _solidBGRX, x = _x, y = _y, w = _w, h = _h, bgrxData = _bgrxData;
- (void)dealloc {
    [_bgrxData release];
    [super dealloc];
}
@end

static inline uint16_t IPSReadU16BE(const uint8_t *p) {
    return (uint16_t)(((uint16_t)p[0] << 8) | (uint16_t)p[1]);
}

static inline uint32_t IPSReadU32BE(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}

static const char kMagic[8] = {'I','P','S','C','R','N','0','3'};
static const NSTimeInterval kPingInterval = 2.0;
static const NSTimeInterval kSilenceLimit = 7.0;
static const uint32_t kControlFlag = 0x80000000u;
static const uint32_t kTileFlag    = 0x40000000u;

@implementation StreamClient {
    NSString *_host;
    uint16_t _port;
    NSString *_clientNonce;
    dispatch_source_t _heartbeat;
    CFAbsoluteTime _lastData;

    int _fd;
    int _listenFD;
    dispatch_source_t _acceptSource;
    dispatch_source_t _readSource;
    dispatch_queue_t _netQueue;
    dispatch_queue_t _decodeQueues[2];
    dispatch_queue_t _commitQueue;
    NSUInteger _decodeTurn;

    NSMutableData *_buffer;
    BOOL _gotHeader;

    // Coalesced Retina/OpenGL ES framebuffer patch queue
    NSLock *_patchLock;
    NSMutableDictionary *_dirtyRegionMap; // key: @(x,y,w,h) -> latest IPSFramePatch
    IPSFramePatch *_pendingFullPatch;
    NSMutableArray *_orderedKeys;

    // Ordered commit reorder map shared strictly on _commitQueue
    NSMutableDictionary *_completedCommits;
    uint64_t _enqueuedCommitTicket;
    uint64_t _nextCommitTicket;
    uint64_t _lastAcceptedTileWireSeq;
    BOOL _wireHasKeyframe;

    uint64_t _frameSequence;
    uint64_t _displayedSequence;
    uint64_t _latestEnqueuedSeq;
    uint64_t _latestFullSeqEnqueued;
    uint64_t _lastFullSeqCommitted;
    BOOL _hasBaseFrame;
    BOOL _needsSync;
    BOOL _inTileSession;
    CFAbsoluteTime _lastSyncReqTime;
    NSUInteger _pendingDecodes;
    NSLock *_seqLock;

    double _timebaseMS;
    BOOL _running;
    BOOL _listenMode;

    TurboDecoder *_decoders[2];
}

@synthesize delegate = _delegate;
@synthesize deviceID = _deviceID;
@synthesize deviceKey = _deviceKey;
@synthesize pin = _pin;
@synthesize frameWidth = _frameWidth;
@synthesize frameHeight = _frameHeight;
@synthesize connected = _connected;
@synthesize running = _running;
@synthesize hasBaseFrame = _hasBaseFrame;
@synthesize requestedMode = _requestedMode;
@synthesize framesReceived = _framesReceived;
@synthesize framesDecoded = _framesDecoded;
@synthesize framesDropped = _framesDropped;
@synthesize bytesReceived = _bytesReceived;
@synthesize lastDecodeMS = _lastDecodeMS;
@synthesize averageDecodeMS = _averageDecodeMS;

- (id)initWithHost:(NSString *)host port:(uint16_t)port {
    self = [super init];
    if (self) {
        _host = [host retain];
        _port = port;
        _fd = -1;
        _listenFD = -1;
        _buffer = [[NSMutableData alloc] initWithCapacity:512 * 1024];
        _patchLock = [[NSLock alloc] init];
        _seqLock = [[NSLock alloc] init];
        _dirtyRegionMap = [[NSMutableDictionary alloc] initWithCapacity:64];
        _orderedKeys = [[NSMutableArray alloc] initWithCapacity:64];
        _completedCommits = [[NSMutableDictionary alloc] initWithCapacity:8];

        _netQueue = dispatch_queue_create("ipadscreen.net", DISPATCH_QUEUE_SERIAL);
        _decodeQueues[0] = dispatch_queue_create("ipadscreen.decode0", DISPATCH_QUEUE_SERIAL);
        _decodeQueues[1] = dispatch_queue_create("ipadscreen.decode1", DISPATCH_QUEUE_SERIAL);
        _commitQueue = dispatch_queue_create("ipadscreen.commit", DISPATCH_QUEUE_SERIAL);

        _decoders[0] = [[TurboDecoder alloc] initWithPoolSize:5];
        _decoders[1] = [[TurboDecoder alloc] initWithPoolSize:5];

        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);
        _timebaseMS = (double)tb.numer / (double)tb.denom / 1e6;
    }
    return self;
}

- (void)dealloc {
    [self stop];
    [_host release];
    [_requestedMode release];
    [_deviceID release];
    [_deviceKey release];
    [_pin release];
    [_clientNonce release];
    [_buffer release];
    [_patchLock release];
    [_seqLock release];
    [_dirtyRegionMap release];
    [_orderedKeys release];
    [_pendingFullPatch release];
    [_completedCommits release];
    if (_netQueue) dispatch_release(_netQueue);
    if (_decodeQueues[0]) dispatch_release(_decodeQueues[0]);
    if (_decodeQueues[1]) dispatch_release(_decodeQueues[1]);
    if (_commitQueue) dispatch_release(_commitQueue);
    [_decoders[0] release];
    [_decoders[1] release];
    [super dealloc];
}

- (id)initWithListenPort:(uint16_t)port {
    self = [self initWithHost:nil port:port];
    if (self) _listenMode = YES;
    return self;
}

#pragma mark - Connection

- (void)start {
    if (_running) return;
    _running = YES;
    dispatch_async(_netQueue, ^{ [self connectAndRun]; });
}

- (void)stop {
    _running = NO;
    [self stopHeartbeat];
    if (_acceptSource) {
        dispatch_source_cancel(_acceptSource);
        dispatch_release(_acceptSource);
        _acceptSource = NULL;
        _listenFD = -1;
    }
    if (_readSource) {
        dispatch_source_cancel(_readSource);
        dispatch_release(_readSource);
        _readSource = NULL;
    }
    _connected = NO;
}

- (void)listenAndRun {
    if (!_running || _acceptSource) return;

    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) { [self scheduleReconnect]; return; }
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = htons(_port);

    if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) != 0 || listen(srv, 4) != 0) {
        close(srv);
        [self scheduleReconnect];
        return;
    }

    _listenFD = srv;
    fcntl(srv, F_SETFL, O_NONBLOCK);
    _acceptSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, srv, 0, _netQueue);
    dispatch_source_set_event_handler(_acceptSource, ^{
        int fd = accept(_listenFD, NULL, NULL);
        if (fd >= 0) {
            if (_fd >= 0) { close(fd); return; }
            [self configureAndBegin:fd];
        }
    });
    dispatch_source_set_cancel_handler(_acceptSource, ^{ close(srv); });
    dispatch_resume(_acceptSource);
}

- (void)configureAndBegin:(int)fd {
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
    int rcvbuf = 512 * 1024;
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &rcvbuf, sizeof(rcvbuf));

    [self beginReadingOnSocket:fd];
    [self sendControl:[NSString stringWithFormat:@"hello id=%@ cap=tiles,lz4,solid,kf,cursor%@",
                       _deviceID, _deviceKey ? @"" : @" pair"]];
}

- (void)connectAndRun {
    if (!_running) return;
    if (_listenMode) { [self listenAndRun]; return; }

    struct addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    char portStr[8];
    snprintf(portStr, sizeof(portStr), "%u", _port);

    if (getaddrinfo([_host UTF8String], portStr, &hints, &res) != 0 || !res) {
        [self scheduleReconnect];
        return;
    }

    int fd = socket(res->ai_family, res->ai_socktype, res->ai_protocol);
    if (fd < 0) {
        freeaddrinfo(res);
        [self scheduleReconnect];
        return;
    }

    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
    int rcvbuf = 512 * 1024;
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &rcvbuf, sizeof(rcvbuf));

    if (connect(fd, res->ai_addr, res->ai_addrlen) != 0) {
        close(fd);
        freeaddrinfo(res);
        [self scheduleReconnect];
        return;
    }
    freeaddrinfo(res);

    [_clientNonce release];
    _clientNonce = [IPSRandomHex(16) copy];
    NSString *modeParam = _requestedMode ? [@"&mode=" stringByAppendingString:_requestedMode] : @"";
    NSString *request = [NSString stringWithFormat:
        @"GET /raw?id=%@&cn=%@&cap=tiles,lz4,solid,kf,cursor%@ HTTP/1.1\r\nHost: ipadscreen\r\n\r\n",
        _deviceID, _clientNonce, modeParam];
    const char *req = [request UTF8String];
    if (send(fd, req, strlen(req), 0) < 0) {
        close(fd);
        [self scheduleReconnect];
        return;
    }

    [self beginReadingOnSocket:fd];
}

- (void)beginReadingOnSocket:(int)fd {
    fcntl(fd, F_SETFL, O_NONBLOCK);
    _fd = fd;
    [_buffer setLength:0];
    _gotHeader = NO;
    _framesReceived = 0;
    _lastData = CFAbsoluteTimeGetCurrent();

    [_patchLock lock];
    [_dirtyRegionMap removeAllObjects];
    [_orderedKeys removeAllObjects];
    [_pendingFullPatch release];
    _pendingFullPatch = nil;
    _displayedSequence = 0;
    [_patchLock unlock];

    [_seqLock lock];
    _frameSequence = 0;
    _latestEnqueuedSeq = 0;
    _latestFullSeqEnqueued = 0;
    _lastFullSeqCommitted = 0;
    _lastAcceptedTileWireSeq = 0;
    _enqueuedCommitTicket = 0;
    _nextCommitTicket = 1;
    _wireHasKeyframe = NO;
    _pendingDecodes = 0;
    _hasBaseFrame = NO;
    _needsSync = YES;
    _inTileSession = NO;
    _lastSyncReqTime = 0;
    [_seqLock unlock];

    dispatch_async(_commitQueue, ^{
        [_completedCommits removeAllObjects];
    });

    [self startHeartbeat];

    _readSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, fd, 0, _netQueue);
    dispatch_source_set_event_handler(_readSource, ^{ [self readAvailable]; });
    dispatch_source_set_cancel_handler(_readSource, ^{ close(fd); });
    _connected = YES;
    dispatch_resume(_readSource);
}

- (void)scheduleReconnect {
    _connected = NO;
    if (!_running) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   _netQueue, ^{ [self connectAndRun]; });
}

#pragma mark - Reading

- (void)readAvailable {
    @autoreleasepool {
        uint8_t chunk[64 * 1024];
        for (;;) {
            ssize_t n = read(_fd, chunk, sizeof(chunk));
            if (n > 0) {
                _lastData = CFAbsoluteTimeGetCurrent();
                [_buffer appendBytes:chunk length:(NSUInteger)n];
                _bytesReceived += (uint64_t)n;
                continue;
            }
            if (n == 0) { [self handleDisconnect]; return; }
            if (errno == EAGAIN || errno == EWOULDBLOCK) break;
            if (errno == EINTR) continue;
            [self handleDisconnect];
            return;
        }
        [self drainBuffer];
    }
}

- (void)handleDisconnect {
    [self stopHeartbeat];
    if (_readSource) {
        dispatch_source_cancel(_readSource);
        dispatch_release(_readSource);
        _readSource = NULL;
    }
        _fd = -1;
        _connected = NO;
        [_seqLock lock];
        _hasBaseFrame = NO;
        _needsSync = YES;
        [_seqLock unlock];
        if (_listenMode && _acceptSource) return;
    [self scheduleReconnect];
}

- (void)drainBuffer {
    const uint8_t *bytes = (const uint8_t *)[_buffer bytes];
    NSUInteger len = [_buffer length];
    NSUInteger offset = 0;

    if (!_gotHeader) {
        if (len < 16) return;
        if (memcmp(bytes, kMagic, 8) != 0) {
            [self handleDisconnect];
            return;
        }
        _frameWidth  = (NSUInteger)IPSReadU32BE(bytes + 8);
        _frameHeight = (NSUInteger)IPSReadU32BE(bytes + 12);
        _gotHeader = YES;
        offset = 16;
    }

    NSData *latestFullJPEG = nil;
    uint64_t latestFullSeq = 0;

    while (offset + 4 <= len) {
        uint32_t packetLen = IPSReadU32BE(bytes + offset);

        if (packetLen & kControlFlag) {
            uint32_t msgLen = packetLen & ~kControlFlag;
            if (msgLen > 32768) {
                [latestFullJPEG release];
                [self handleDisconnect];
                return;
            }
            if (offset + 4 + msgLen > len) break;

            NSString *message = [[NSString alloc] initWithBytes:(bytes + offset + 4)
                                                         length:msgLen
                                                       encoding:NSUTF8StringEncoding];
            offset += 4 + msgLen;
            if (message) [self handleControl:message];
            [message release];
            continue;
        }

        if (packetLen & kTileFlag) {
            uint32_t tileBatchLen = packetLen & ~(kControlFlag | kTileFlag);
            if (tileBatchLen < 8 || tileBatchLen > 16 * 1024 * 1024) {
                [latestFullJPEG release];
                [self handleDisconnect];
                return;
            }
            if (offset + 4 + tileBatchLen > len) break;

            // Preserve any pending full-frame keyframe BEFORE enqueueing subsequent incremental tiles
            if (latestFullJPEG) {
                [self decodeFullJPEGAsync:latestFullJPEG sequence:latestFullSeq];
                [latestFullJPEG release];
                latestFullJPEG = nil;
            }
            _inTileSession = YES;
            NSData *batchData = [[NSData alloc] initWithBytes:(bytes + offset + 4) length:tileBatchLen];
            offset += 4 + tileBatchLen;
            _framesReceived++;
            uint64_t seq = ++_frameSequence;
            [self decodeTileBatchAsync:batchData sequence:seq];
            [batchData release];
            continue;
        }

        uint32_t frameLen = packetLen;
        if (frameLen == 0 || frameLen > 16 * 1024 * 1024) {
            [latestFullJPEG release];
            [self handleDisconnect];
            return;
        }
        if (offset + 4 + frameLen > len) break;

        if (latestFullJPEG) {
            [latestFullJPEG release];
            _framesDropped++;
        }
        latestFullJPEG = [[NSData alloc] initWithBytes:(bytes + offset + 4) length:frameLen];
        offset += 4 + frameLen;
        _framesReceived++;
        latestFullSeq = ++_frameSequence;
    }

    if (latestFullJPEG) {
        [self decodeFullJPEGAsync:latestFullJPEG sequence:latestFullSeq];
        [latestFullJPEG release];
    }

    if (offset > 0) {
        [_buffer replaceBytesInRange:NSMakeRange(0, offset) withBytes:NULL length:0];
    }
}

#pragma mark - Heartbeat & Handshake

- (void)startHeartbeat {
    [self stopHeartbeat];
    _heartbeat = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _netQueue);
    dispatch_source_set_timer(_heartbeat,
                              dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPingInterval * NSEC_PER_SEC)),
                              (uint64_t)(kPingInterval * NSEC_PER_SEC), NSEC_PER_SEC / 10);
    dispatch_source_set_event_handler(_heartbeat, ^{
        if (_fd < 0) return;
        if (CFAbsoluteTimeGetCurrent() - _lastData > kSilenceLimit) {
            [self handleDisconnect];
            return;
        }
        [self sendControl:@"ping"];
    });
    dispatch_resume(_heartbeat);
}

- (void)stopHeartbeat {
    if (!_heartbeat) return;
    dispatch_source_cancel(_heartbeat);
    dispatch_release(_heartbeat);
    _heartbeat = NULL;
}

- (void)handleControl:(NSString *)message {
    if ([message isEqualToString:@"ping"]) return;

    if ([message hasPrefix:@"hello="]) {
        NSArray *parts = [[message substringFromIndex:6] componentsSeparatedByString:@":"];
        if (!_deviceKey || parts.count != 2) { [self deliverControl:@"auth=impostor"]; return; }
        NSString *serverNonce = [parts objectAtIndex:0];
        NSString *expected = IPSProof(_deviceKey, @"S", _clientNonce, serverNonce);
        if (!IPSEqual([parts objectAtIndex:1], expected)) { [self deliverControl:@"auth=impostor"]; return; }
        [self sendControl:[@"proof=" stringByAppendingString:IPSProof(_deviceKey, @"C", _clientNonce, serverNonce)]];
        return;
    }

    if ([message hasPrefix:@"pin="]) {
        if (_deviceKey) { [self deliverControl:@"auth=forgotten"]; return; }
        if (_pin.length == 0) { [self deliverControl:@"auth=required"]; return; }
        NSData *pinKey = [_pin dataUsingEncoding:NSUTF8StringEncoding];
        NSString *serverNonce = [message substringFromIndex:4];
        [self sendControl:[@"pin=" stringByAppendingString:IPSProof(pinKey, @"P", _clientNonce, serverNonce)]];
        return;
    }

    if ([message hasPrefix:@"key="]) {
        NSString *keyHex = [message substringFromIndex:4];
        NSData *key = IPSDataFromHex(keyHex);
        if (key.length != 32) return;
        self.deviceKey = key;
        self.pin = nil;
        NSString *copy = [keyHex copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([_delegate respondsToSelector:@selector(streamClient:didReceiveDeviceKey:)]) {
                [_delegate streamClient:self didReceiveDeviceKey:copy];
            }
            [copy release];
        });
        return;
    }

    [self deliverControl:message];
}

- (void)deliverControl:(NSString *)message {
    NSString *copy = [message copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([_delegate respondsToSelector:@selector(streamClient:didReceiveControl:)]) {
            [_delegate streamClient:self didReceiveControl:copy];
        }
        [copy release];
    });
}

- (void)sendControl:(NSString *)message {
    NSString *line = [message stringByAppendingString:@"\n"];
    NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
    dispatch_block_t work = ^{
        if (_fd < 0) return;
        send(_fd, data.bytes, data.length, 0);
    };
    if (dispatch_get_current_queue() == _netQueue) {
        work();
    } else {
        dispatch_sync(_netQueue, work);
    }
}

#pragma mark - Decoding (Full-Frame + Hybrid Retina Tiles)

- (NSUInteger)queueDepth {
    [_seqLock lock];
    NSUInteger qd = _pendingDecodes;
    [_seqLock unlock];
    return qd;
}

- (void)requestResyncThrottled {
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    BOOL sendNow = NO;
    [_seqLock lock];
    _needsSync = YES;
    if (_connected && (now - _lastSyncReqTime >= 0.25)) {
        _lastSyncReqTime = now;
        sendNow = YES;
    }
    [_seqLock unlock];
    if (sendNow) {
        dispatch_async(_netQueue, ^{
            if (_fd >= 0) {
                const char *msg = "req_sync\n";
                send(_fd, msg, strlen(msg), 0);
            }
        });
    }
}

- (void)enqueueCommitTicket:(uint64_t)ticket
                      valid:(BOOL)valid
                   sequence:(uint64_t)seq
                 isKeyframe:(BOOL)isKF
                  fullPatch:(IPSFramePatch *)fullPatch
                  tileArray:(NSArray *)tiles {
    NSNumber *key = [NSNumber numberWithUnsignedLongLong:ticket];
    NSDictionary *entry = [NSDictionary dictionaryWithObjectsAndKeys:
                           [NSNumber numberWithBool:valid], @"valid",
                           [NSNumber numberWithUnsignedLongLong:seq], @"seq",
                           [NSNumber numberWithBool:isKF], @"kf",
                           fullPatch ? (id)fullPatch : (id)[NSNull null], @"full",
                           tiles ? (id)tiles : (id)[NSNull null], @"tiles",
                           nil];
    [_completedCommits setObject:entry forKey:key];

    // Drain strictly in-order from _nextCommitTicket so dual-core finishes never overtake keyframes
    for (;;) {
        NSNumber *nextKey = [NSNumber numberWithUnsignedLongLong:_nextCommitTicket];
        NSDictionary *nextEntry = [_completedCommits objectForKey:nextKey];
        if (!nextEntry) break;

        [nextEntry retain];
        [_completedCommits removeObjectForKey:nextKey];
        _nextCommitTicket++;

        BOOL eValid = [[nextEntry objectForKey:@"valid"] boolValue];
        BOOL eKF = [[nextEntry objectForKey:@"kf"] boolValue];
        uint64_t eSeq = [[nextEntry objectForKey:@"seq"] unsignedLongLongValue];

        if (!eValid) {
            [_seqLock lock];
            _needsSync = YES;
            _framesDropped++;
            [_seqLock unlock];
            [self requestResyncThrottled];
            [nextEntry release];
            continue;
        }

        if (eKF) {
            id fObj = [nextEntry objectForKey:@"full"];
            id tObj = [nextEntry objectForKey:@"tiles"];
            [_patchLock lock];
            if (eSeq >= _lastFullSeqCommitted) {
                _lastFullSeqCommitted = eSeq;
                if (eSeq > _displayedSequence) _displayedSequence = eSeq;
                [_dirtyRegionMap removeAllObjects];
                [_orderedKeys removeAllObjects];
                [_pendingFullPatch release];
                _pendingFullPatch = nil;

                if ([fObj isKindOfClass:[IPSFramePatch class]]) {
                    _pendingFullPatch = [(IPSFramePatch *)fObj retain];
                } else if ([tObj isKindOfClass:[NSArray class]]) {
                    for (IPSFramePatch *patch in (NSArray *)tObj) {
                        NSString *pk = [NSString stringWithFormat:@"%u_%u_%u_%u", patch.x, patch.y, patch.w, patch.h];
                        if (![_dirtyRegionMap objectForKey:pk]) {
                            [_orderedKeys addObject:pk];
                        }
                        [_dirtyRegionMap setObject:patch forKey:pk];
                    }
                }
                _framesDecoded++;
                [_seqLock lock];
                _hasBaseFrame = YES;
                _needsSync = NO;
                [_seqLock unlock];
            } else {
                _framesDropped++;
            }
            [_patchLock unlock];
        } else {
            [_seqLock lock];
            BOOL okToApply = (_hasBaseFrame && !_needsSync);
            [_seqLock unlock];
            if (!okToApply) {
                _framesDropped++;
                [nextEntry release];
                continue;
            }
            id tObj = [nextEntry objectForKey:@"tiles"];
            if ([tObj isKindOfClass:[NSArray class]] && [(NSArray *)tObj count] > 0) {
                [_patchLock lock];
                for (IPSFramePatch *patch in (NSArray *)tObj) {
                    NSString *pk = [NSString stringWithFormat:@"%u_%u_%u_%u", patch.x, patch.y, patch.w, patch.h];
                    if (![_dirtyRegionMap objectForKey:pk]) {
                        [_orderedKeys addObject:pk];
                    }
                    [_dirtyRegionMap setObject:patch forKey:pk];
                }
                if (eSeq > _displayedSequence) _displayedSequence = eSeq;
                _framesDecoded++;
                [_patchLock unlock];
            }
        }
        [nextEntry release];
    }
}

- (void)decodeFullJPEGAsync:(NSData *)jpeg sequence:(uint64_t)seq {
    [_seqLock lock];
    if (seq > _latestEnqueuedSeq) _latestEnqueuedSeq = seq;
    if (seq > _latestFullSeqEnqueued) _latestFullSeqEnqueued = seq;
    BOOL needResyncPriority = (_needsSync || !_hasBaseFrame);
    if (_pendingDecodes >= (needResyncPriority ? 10 : 4) && _hasBaseFrame) {
        _framesDropped++;
        [_seqLock unlock];
        return;
    }
    _pendingDecodes++;
    _wireHasKeyframe = YES;
    _lastAcceptedTileWireSeq = 0;
    uint64_t ticket = ++_enqueuedCommitTicket;
    [_seqLock unlock];

    NSData *retained = [jpeg retain];
    NSUInteger slot = _decodeTurn % 2;
    dispatch_queue_t q = _decodeQueues[slot];
    TurboDecoder *decoder = _decoders[slot];
    _decodeTurn++;

    dispatch_async(q, ^{
        @autoreleasepool {
            [_seqLock lock];
            uint64_t newestFull = _latestFullSeqEnqueued;
            [_seqLock unlock];
            if (seq < newestFull) {
                [retained release];
                [_seqLock lock];
                if (_pendingDecodes > 0) _pendingDecodes--;
                [_seqLock unlock];
                dispatch_async(_commitQueue, ^{
                    [self enqueueCommitTicket:ticket valid:YES sequence:seq isKeyframe:NO fullPatch:nil tileArray:nil];
                });
                return;
            }

            uint64_t t0 = mach_absolute_time();
            NSMutableData *bgrx = [[NSMutableData alloc] init];
            NSUInteger w = 0, h = 0;
            BOOL ok = [decoder decode:retained intoMutableData:bgrx outWidth:&w outHeight:&h];
            uint64_t t1 = mach_absolute_time();
            [retained release];

            [_seqLock lock];
            if (_pendingDecodes > 0) _pendingDecodes--;
            [_seqLock unlock];

            if (!ok || w == 0 || h == 0) {
                [bgrx release];
                dispatch_async(_commitQueue, ^{
                    [self enqueueCommitTicket:ticket valid:NO sequence:seq isKeyframe:YES fullPatch:nil tileArray:nil];
                });
                return;
            }

            double ms = (double)(t1 - t0) * _timebaseMS;
            _lastDecodeMS = ms;
            _averageDecodeMS = (_averageDecodeMS == 0.0) ? ms : (_averageDecodeMS * 0.9 + ms * 0.1);

            IPSFramePatch *patch = [[IPSFramePatch alloc] init];
            patch.sequence = seq;
            patch.isFullFrame = YES;
            patch.isKeyframe = YES;
            patch.x = 0; patch.y = 0;
            patch.w = (uint16_t)w; patch.h = (uint16_t)h;
            patch.bgrxData = bgrx;
            [bgrx release];

            dispatch_async(_commitQueue, ^{
                [self enqueueCommitTicket:ticket valid:YES sequence:seq isKeyframe:YES fullPatch:patch tileArray:nil];
                [patch release];
            });
        }
    });
}

- (void)decodeTileBatchAsync:(NSData *)batch sequence:(uint64_t)seq {
    const uint8_t *rawBytes = (const uint8_t *)[batch bytes];
    NSUInteger len = [batch length];
    if (len < 8) {
        _framesDropped++;
        [self requestResyncThrottled];
        return;
    }

    uint32_t batchSeq = IPSReadU32BE(rawBytes);
    uint16_t batchFlags = IPSReadU16BE(rawBytes + 4);
    uint16_t tileCount = IPSReadU16BE(rawBytes + 6);
    BOOL isKF = ((batchFlags & 0x0001u) != 0);

    // Wire sequence validation directly on _netQueue before allocating worker tickets
    [_seqLock lock];
    if (seq > _latestEnqueuedSeq) _latestEnqueuedSeq = seq;
    if (isKF) {
        if (seq > _latestFullSeqEnqueued) _latestFullSeqEnqueued = seq;
        _wireHasKeyframe = YES;
        _lastAcceptedTileWireSeq = 0;
        _needsSync = NO;
    } else {
        if (!_wireHasKeyframe || _needsSync || _pendingDecodes >= 6 || batchSeq != (uint32_t)(_lastAcceptedTileWireSeq + 1)) {
            _framesDropped++;
            _needsSync = YES;
            [_seqLock unlock];
            [self requestResyncThrottled];
            return;
        }
        _lastAcceptedTileWireSeq = batchSeq;
    }
    _pendingDecodes++;
    uint64_t ticket = ++_enqueuedCommitTicket;
    [_seqLock unlock];

    // Parse compact descriptor offsets on _netQueue (takes <0.02 ms) & balance across both A6X cores
    typedef struct {
        uint16_t slotIdx;
        uint16_t x, y, w, h;
        uint8_t codec;
        uint32_t dataOff;
        uint32_t dataLen;
    } IPSTileJob;

    NSMutableData *jobs0Data = [[NSMutableData alloc] initWithCapacity:sizeof(IPSTileJob) * (1 + tileCount / 2)];
    NSMutableData *jobs1Data = [[NSMutableData alloc] initWithCapacity:sizeof(IPSTileJob) * (1 + tileCount / 2)];
    uint64_t cost0 = 0, cost1 = 0;
    BOOL headerOK = YES;
    NSUInteger pos = 8;

    for (uint16_t i = 0; i < tileCount; i++) {
        if (pos + 14 > len) { headerOK = NO; break; }
        IPSTileJob job;
        job.slotIdx = i;
        job.x = IPSReadU16BE(rawBytes + pos);
        job.y = IPSReadU16BE(rawBytes + pos + 2);
        job.w = IPSReadU16BE(rawBytes + pos + 4);
        job.h = IPSReadU16BE(rawBytes + pos + 6);
        job.codec = rawBytes[pos + 8];
        job.dataLen = IPSReadU32BE(rawBytes + pos + 10);
        pos += 14;
        if (pos + job.dataLen > len || job.w == 0 || job.h == 0) { headerOK = NO; break; }
        job.dataOff = (uint32_t)pos;
        pos += job.dataLen;

        uint64_t wCost = (job.codec == 2) ? MAX(1024u, job.dataLen) : (job.codec == 1 ? 2048u : (job.codec == 3 ? 512u : 16u));
        if (cost0 <= cost1) {
            [jobs0Data appendBytes:&job length:sizeof(job)];
            cost0 += wCost;
        } else {
            [jobs1Data appendBytes:&job length:sizeof(job)];
            cost1 += wCost;
        }
    }

    if (!headerOK || tileCount == 0) {
        [jobs0Data release];
        [jobs1Data release];
        [_seqLock lock];
        if (_pendingDecodes > 0) _pendingDecodes--;
        [_seqLock unlock];
        dispatch_async(_commitQueue, ^{
            [self enqueueCommitTicket:ticket valid:NO sequence:seq isKeyframe:isKF fullPatch:nil tileArray:nil];
        });
        return;
    }

    NSData *retained = [batch retain];
    NSMutableArray *slotResults = [[NSMutableArray alloc] initWithCapacity:tileCount];
    for (uint16_t i = 0; i < tileCount; i++) [slotResults addObject:[NSNull null]];

    __block int32_t workerFailed = 0;
    uint64_t tStart = mach_absolute_time();
    dispatch_group_t grp = dispatch_group_create();

    void (^runWorker)(NSData *, TurboDecoder *) = ^(NSData *jobsBuf, TurboDecoder *decoder) {
        @autoreleasepool {
            const uint8_t *basePtr = (const uint8_t *)[retained bytes];
            const IPSTileJob *jobs = (const IPSTileJob *)[jobsBuf bytes];
            NSUInteger count = [jobsBuf length] / sizeof(IPSTileJob);
            NSMutableData *scratch = [[NSMutableData alloc] initWithCapacity:256 * 256 * 4];

            for (NSUInteger k = 0; k < count; k++) {
                if (workerFailed) break;
                const IPSTileJob *jb = &jobs[k];
                const uint8_t *src = basePtr + jb->dataOff;
                NSUInteger needed = (NSUInteger)jb->w * (NSUInteger)jb->h * 4;

                IPSFramePatch *patch = [[IPSFramePatch alloc] init];
                patch.sequence = seq;
                patch.isFullFrame = NO;
                patch.isKeyframe = isKF;
                patch.x = jb->x; patch.y = jb->y; patch.w = jb->w; patch.h = jb->h;

                BOOL tileOK = NO;
                if (jb->codec == 4 && jb->dataLen == 4) {
                    uint32_t bgra = 0;
                    memcpy(&bgra, src, 4);
                    patch.isSolidColor = YES;
                    patch.solidBGRX = bgra;
                    tileOK = YES;
                } else if (jb->codec == 3) {
                    NSMutableData *out = [[NSMutableData alloc] initWithLength:needed];
                    int rc = IPS_LZ4_decompress_safe(src, (uint8_t *)[out mutableBytes], (int)jb->dataLen, (int)needed);
                    if (rc == (int)needed) {
                        patch.bgrxData = out;
                        tileOK = YES;
                    }
                    [out release];
                } else if (jb->codec == 1) {
                    NSMutableData *out = [[NSMutableData alloc] initWithLength:needed];
                    uLongf outLen = (uLongf)needed;
                    if (uncompress((Bytef *)[out mutableBytes], &outLen, src, (uLong)jb->dataLen) == Z_OK && outLen == needed) {
                        patch.bgrxData = out;
                        tileOK = YES;
                    }
                    [out release];
                } else if (jb->codec == 2) {
                    NSData *jdata = [[NSData alloc] initWithBytesNoCopy:(void *)src length:jb->dataLen freeWhenDone:NO];
                    NSUInteger dw = 0, dh = 0;
                    if ([decoder decode:jdata intoMutableData:scratch outWidth:&dw outHeight:&dh] && dw == jb->w && dh == jb->h) {
                        NSMutableData *out = [[NSMutableData alloc] initWithData:scratch];
                        patch.bgrxData = out;
                        [out release];
                        tileOK = YES;
                    }
                    [jdata release];
                } else if (jb->codec == 0 && jb->dataLen == needed) {
                    NSMutableData *out = [[NSMutableData alloc] initWithBytes:src length:needed];
                    patch.bgrxData = out;
                    [out release];
                    tileOK = YES;
                }

                if (!tileOK) {
                    __sync_bool_compare_and_swap(&workerFailed, 0, 1);
                    [patch release];
                    break;
                }
                [slotResults replaceObjectAtIndex:jb->slotIdx withObject:patch];
                [patch release];
            }
            [scratch release];
        }
    };

    if ([jobs0Data length] > 0) {
        dispatch_group_async(grp, _decodeQueues[0], ^{ runWorker(jobs0Data, _decoders[0]); });
    }
    if ([jobs1Data length] > 0) {
        dispatch_group_async(grp, _decodeQueues[1], ^{ runWorker(jobs1Data, _decoders[1]); });
    }

    dispatch_group_notify(grp, _commitQueue, ^{
        uint64_t tEnd = mach_absolute_time();
        [retained release];
        [jobs0Data release];
        [jobs1Data release];
        dispatch_release(grp);

        [_seqLock lock];
        if (_pendingDecodes > 0) _pendingDecodes--;
        [_seqLock unlock];

        if (workerFailed) {
            [self enqueueCommitTicket:ticket valid:NO sequence:seq isKeyframe:isKF fullPatch:nil tileArray:nil];
            [slotResults release];
            return;
        }

        double ms = (double)(tEnd - tStart) * _timebaseMS;
        _lastDecodeMS = ms;
        _averageDecodeMS = (_averageDecodeMS == 0.0) ? ms : (_averageDecodeMS * 0.9 + ms * 0.1);

        [self enqueueCommitTicket:ticket valid:YES sequence:seq isKeyframe:isKF fullPatch:nil tileArray:slotResults];
        [slotResults release];
    });
}

- (NSArray *)takePendingPatches:(uint64_t *)latestSequence {
    [_patchLock lock];
    if (latestSequence) *latestSequence = _displayedSequence;
    if (!_pendingFullPatch && _orderedKeys.count == 0) {
        [_patchLock unlock];
        return nil;
    }
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:1 + _orderedKeys.count];
    if (_pendingFullPatch) {
        [out addObject:_pendingFullPatch];
        [_pendingFullPatch release];
        _pendingFullPatch = nil;
    }
    for (NSString *k in _orderedKeys) {
        IPSFramePatch *p = [_dirtyRegionMap objectForKey:k];
        if (p) [out addObject:p];
    }
    [_dirtyRegionMap removeAllObjects];
    [_orderedKeys removeAllObjects];
    [_patchLock unlock];
    return out;
}

@end
