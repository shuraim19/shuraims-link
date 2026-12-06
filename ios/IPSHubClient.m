#import "IPSHubClient.h"
#import "IPSCrypto.h"
#import "IPSTheme.h"
#import <UIKit/UIKit.h>
#import <CommonCrypto/CommonHMAC.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <netinet/tcp.h>
#import <arpa/inet.h>
#import <unistd.h>
#import <fcntl.h>
#import <errno.h>

NSString * const IPSHubStatusChangedNotification = @"IPSHubStatusChangedNotification";

static NSString * const kHubDeviceIDKey  = @"IPSDeviceID";
static NSString * const kHubDeviceKeyKey = @"IPSDeviceKey";
static NSString * const kHubHostKey      = @"IPSHost";

@implementation IPSHubClient {
    dispatch_queue_t _queue;
    int _listenFD;
    int _fd;
    dispatch_source_t _acceptSrc;
    dispatch_source_t _readSrc;
    NSMutableData *_rxBuf;
    NSMutableDictionary *_pending; // @(reqID) -> copy of IPSHubCompletion
    NSUInteger _nextReqID;
    BOOL _running;
    BOOL _usbConnected;
    NSString *_hostName;
}

@synthesize deviceID = _deviceID;
@synthesize deviceKeyHex = _deviceKeyHex;
@synthesize sessionToken = _sessionToken;
@synthesize wifiHost = _wifiHost;
@synthesize wifiPort = _wifiPort;
@synthesize usbConnected = _usbConnected;
@synthesize hostName = _hostName;

+ (IPSHubClient *)shared {
    static IPSHubClient *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[IPSHubClient alloc] init]; });
    return inst;
}

- (id)init {
    self = [super init];
    if (self) {
        _queue = dispatch_queue_create("com.shuraim.link.hub", DISPATCH_QUEUE_SERIAL);
        _listenFD = -1;
        _fd = -1;
        _wifiPort = 8767;
        _rxBuf = [[NSMutableData alloc] initWithCapacity:64 * 1024];
        _pending = [[NSMutableDictionary alloc] init];

        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        NSString *did = [d stringForKey:kHubDeviceIDKey];
        if (did.length != 32) {
            did = IPSRandomHex(16);
            [d setObject:did forKey:kHubDeviceIDKey];
            [d synchronize];
        }
        _deviceID = [did copy];
        _deviceKeyHex = [[d stringForKey:kHubDeviceKeyKey] copy];
        _wifiHost = [[d stringForKey:kHubHostKey] copy];
    }
    return self;
}

- (void)dealloc {
    [self stop];
    [_deviceID release];
    [_deviceKeyHex release];
    [_sessionToken release];
    [_wifiHost release];
    [_hostName release];
    [_rxBuf release];
    [_pending release];
    if (_queue) dispatch_release(_queue);
    [super dealloc];
}

- (NSString *)transportLabel {
    if (_usbConnected) return @"USB Hub";
    if (_wifiHost.length > 0 && _deviceKeyHex.length == 64) return @"Wi-Fi";
    return @"Standalone";
}

- (void)start {
    dispatch_async(_queue, ^{
        if (_running) return;
        _running = YES;
        [self startUSBListener];
    });
}

- (void)stop {
    dispatch_async(_queue, ^{
        _running = NO;
        [self closeClient];
        if (_acceptSrc) {
            dispatch_source_cancel(_acceptSrc);
            dispatch_release(_acceptSrc);
            _acceptSrc = NULL;
            _listenFD = -1;
        }
    });
}

- (void)startUSBListener {
    if (_acceptSrc) return;
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) return;
    int one = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = htons(8768);

    if (bind(srv, (struct sockaddr *)&addr, sizeof(addr)) != 0 || listen(srv, 4) != 0) {
        close(srv);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), _queue, ^{
            if (_running) [self startUSBListener];
        });
        return;
    }
    fcntl(srv, F_SETFL, O_NONBLOCK);
    _listenFD = srv;
    _acceptSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, srv, 0, _queue);
    dispatch_source_set_event_handler(_acceptSrc, ^{
        int fd = accept(_listenFD, NULL, NULL);
        if (fd >= 0) {
            if (_fd >= 0) { close(fd); return; }
            [self beginClientFD:fd];
        }
    });
    dispatch_source_set_cancel_handler(_acceptSrc, ^{ close(srv); });
    dispatch_resume(_acceptSrc);
}

- (void)beginClientFD:(int)fd {
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
    fcntl(fd, F_SETFL, O_NONBLOCK);

    _fd = fd;
    [_rxBuf setLength:0];
    _readSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, fd, 0, _queue);
    dispatch_source_set_event_handler(_readSrc, ^{ [self readUSB]; });
    dispatch_source_set_cancel_handler(_readSrc, ^{ close(fd); });
    dispatch_resume(_readSrc);

    UIDevice *dev = [UIDevice currentDevice];
    NSDictionary *hello = [NSDictionary dictionaryWithObjectsAndKeys:
        @"hello", @"type",
        _deviceID ?: @"", @"device_id",
        dev.name ?: @"iPad", @"device_name",
        dev.systemVersion ?: @"10.3.4", @"ios_version",
        dev.model ?: @"iPad", @"model",
        nil];
    [self sendUSBJSON:hello];
}

- (void)closeClient {
    if (_readSrc) {
        dispatch_source_cancel(_readSrc);
        dispatch_release(_readSrc);
        _readSrc = NULL;
    }
    _fd = -1;
    BOOL changed = _usbConnected;
    _usbConnected = NO;

    NSError *err = [NSError errorWithDomain:@"IPSHub" code:-1 userInfo:[NSDictionary dictionaryWithObject:@"USB Hub disconnected" forKey:NSLocalizedDescriptionKey]];
    for (NSNumber *key in [_pending allKeys]) {
        IPSHubCompletion cb = [_pending objectForKey:key];
        dispatch_async(dispatch_get_main_queue(), ^{ cb(0, nil, nil, err); });
    }
    [_pending removeAllObjects];

    if (changed) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:IPSHubStatusChangedNotification object:self];
        });
    }
}

- (void)sendUSBJSON:(NSDictionary *)obj {
    if (_fd < 0) return;
    NSData *json = [NSJSONSerialization dataWithJSONObject:obj options:0 error:nil];
    if (!json) return;
    uint32_t netLen = htonl((uint32_t)json.length);
    NSMutableData *pkt = [NSMutableData dataWithCapacity:4 + json.length];
    [pkt appendBytes:&netLen length:4];
    [pkt appendData:json];

    const uint8_t *p = (const uint8_t *)pkt.bytes;
    NSUInteger rem = pkt.length;
    while (rem > 0) {
        ssize_t n = send(_fd, p, rem, 0);
        if (n > 0) { p += n; rem -= (NSUInteger)n; continue; }
        if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)) {
            usleep(1000);
            continue;
        }
        [self closeClient];
        return;
    }
}

- (void)readUSB {
    uint8_t buf[65536];
    for (;;) {
        ssize_t n = read(_fd, buf, sizeof(buf));
        if (n > 0) {
            [_rxBuf appendBytes:buf length:(NSUInteger)n];
            continue;
        }
        if (n == 0) { [self closeClient]; return; }
        if (errno == EAGAIN || errno == EWOULDBLOCK) break;
        if (errno == EINTR) continue;
        [self closeClient];
        return;
    }

    while (_rxBuf.length >= 4) {
        uint32_t netLen = 0;
        memcpy(&netLen, _rxBuf.bytes, 4);
        uint32_t plen = ntohl(netLen);
        if (plen == 0 || plen > 32 * 1024 * 1024) { [self closeClient]; return; }
        if (_rxBuf.length < 4 + plen) break;
        NSData *jsonData = [NSData dataWithBytes:((const uint8_t *)_rxBuf.bytes) + 4 length:plen];
        [_rxBuf replaceBytesInRange:NSMakeRange(0, 4 + plen) withBytes:NULL length:0];

        NSDictionary *msg = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
        if (![msg isKindOfClass:[NSDictionary class]]) continue;
        NSString *type = [msg objectForKey:@"type"];
        if ([type isEqualToString:@"ping"]) {
            [self sendUSBJSON:[NSDictionary dictionaryWithObject:@"pong" forKey:@"type"]];
        } else if ([type isEqualToString:@"welcome"]) {
            NSString *khex = [msg objectForKey:@"device_key"];
            NSString *tok = [msg objectForKey:@"session_token"];
            NSString *hname = [msg objectForKey:@"host_name"];
            if (khex.length == 64) {
                self.deviceKeyHex = khex;
                NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
                [d setObject:khex forKey:kHubDeviceKeyKey];
                [d synchronize];
            }
            if (tok) self.sessionToken = tok;
            [_hostName release];
            _hostName = [hname copy];
            _usbConnected = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:IPSHubStatusChangedNotification object:self];
            });
        } else if ([type isEqualToString:@"resp"]) {
            NSNumber *reqID = [msg objectForKey:@"id"];
            IPSHubCompletion cb = [[[_pending objectForKey:reqID] retain] autorelease];
            if (!cb) continue;
            [_pending removeObjectForKey:reqID];

            NSInteger status = [[msg objectForKey:@"status"] integerValue];
            NSString *b64 = [msg objectForKey:@"body_b64"];
            NSData *raw = [IPSTheme base64Decode:b64];
            NSDictionary *parsed = nil;
            if (raw.length > 0) {
                id obj = [NSJSONSerialization JSONObjectWithData:raw options:0 error:nil];
                if ([obj isKindOfClass:[NSDictionary class]]) parsed = obj;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                cb(status, parsed, raw, nil);
            });
        }
    }
}

#pragma mark - Request Signing

- (NSDictionary *)signedHeadersForMethod:(NSString *)method path:(NSString *)path body:(NSData *)body extra:(NSDictionary *)extra {
    NSMutableDictionary *hdrs = [NSMutableDictionary dictionary];
    if (extra) [hdrs addEntriesFromDictionary:extra];
    if (_deviceID) [hdrs setObject:_deviceID forKey:@"X-Link-Device"];
    if (_sessionToken.length > 0) {
        [hdrs setObject:_sessionToken forKey:@"X-Link-Token"];
    }
    if (_deviceKeyHex.length == 64) {
        NSString *ts = [NSString stringWithFormat:@"%ld", (long)time(NULL)];
        NSString *nonce = IPSRandomHex(8);
        NSString *bodyHash = [IPSTheme sha256Hex:(body ?: [NSData data])];
        NSString *canon = [NSString stringWithFormat:@"%@\n%@\n%@\n%@\n%@",
                           [method uppercaseString], path, ts, nonce, bodyHash];
        NSData *key = IPSDataFromHex(_deviceKeyHex);
        NSData *cData = [canon dataUsingEncoding:NSUTF8StringEncoding];
        unsigned char mac[CC_SHA256_DIGEST_LENGTH];
        CCHmac(kCCHmacAlgSHA256, key.bytes, key.length, cData.bytes, cData.length, mac);
        NSMutableString *sig = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
        for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [sig appendFormat:@"%02x", mac[i]];

        [hdrs setObject:ts forKey:@"X-Link-Timestamp"];
        [hdrs setObject:nonce forKey:@"X-Link-Nonce"];
        [hdrs setObject:sig forKey:@"X-Link-Signature"];
    }
    return hdrs;
}

#pragma mark - Public API

- (void)get:(NSString *)path completion:(IPSHubCompletion)completion {
    [self requestMethod:@"GET" path:path headers:nil body:nil completion:completion];
}

- (void)post:(NSString *)path json:(NSDictionary *)body completion:(IPSHubCompletion)completion {
    NSData *data = body ? [NSJSONSerialization dataWithJSONObject:body options:0 error:nil] : nil;
    NSDictionary *hdrs = [NSDictionary dictionaryWithObject:@"application/json" forKey:@"Content-Type"];
    [self requestMethod:@"POST" path:path headers:hdrs body:data completion:completion];
}

- (void)requestMethod:(NSString *)method
                 path:(NSString *)path
              headers:(NSDictionary *)extraHeaders
                 body:(NSData *)body
           completion:(IPSHubCompletion)completion {
    IPSHubCompletion cbCopy = [[completion copy] autorelease];
    dispatch_async(_queue, ^{
        NSDictionary *signedHdrs = [self signedHeadersForMethod:method path:path body:body extra:extraHeaders];
        if (_usbConnected && _fd >= 0) {
            NSNumber *reqID = [NSNumber numberWithUnsignedInteger:++_nextReqID];
            if (cbCopy) [_pending setObject:[[cbCopy copy] autorelease] forKey:reqID];
            NSMutableDictionary *msg = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                @"req", @"type",
                reqID, @"id",
                method, @"method",
                path, @"path",
                signedHdrs, @"headers",
                nil];
            if (body.length > 0) {
                [msg setObject:[IPSTheme base64Encode:body] forKey:@"body_b64"];
            }
            [self sendUSBJSON:msg];
            return;
        }

        // Wi-Fi HTTP fallback
        if (_wifiHost.length == 0) {
            if (cbCopy) {
                NSError *err = [NSError errorWithDomain:@"IPSHub" code:-2 userInfo:[NSDictionary dictionaryWithObject:@"Not connected to MacBook Hub (attach USB or configure Wi-Fi host)" forKey:NSLocalizedDescriptionKey]];
                dispatch_async(dispatch_get_main_queue(), ^{ cbCopy(0, nil, nil, err); });
            }
            return;
        }

        NSURL *url = [self wifiURLForPath:path];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10.0];
        [req setHTTPMethod:method];
        for (NSString *k in signedHdrs) {
            [req setValue:[signedHdrs objectForKey:k] forHTTPHeaderField:k];
        }
        if (body.length > 0) [req setHTTPBody:body];

        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            NSHTTPURLResponse *resp = nil;
            NSError *err = nil;
            NSData *raw = [NSURLConnection sendSynchronousRequest:req returningResponse:&resp error:&err];
            NSDictionary *parsed = nil;
            if (raw.length > 0) {
                id obj = [NSJSONSerialization JSONObjectWithData:raw options:0 error:nil];
                if ([obj isKindOfClass:[NSDictionary class]]) parsed = obj;
            }
            NSInteger code = resp ? resp.statusCode : 0;
            if (cbCopy) {
                dispatch_async(dispatch_get_main_queue(), ^{ cbCopy(code, parsed, raw, err); });
            }
        });
    });
}

- (void)pairWithPin:(NSString *)pin completion:(void (^)(BOOL, NSString *))completion {
    NSString *cn = IPSRandomHex(16);
    NSDictionary *cBody = [NSDictionary dictionaryWithObjectsAndKeys:_deviceID ?: @"", @"device_id", cn, @"client_nonce", nil];
    [self post:@"/api/v1/pair/challenge" json:cBody completion:^(NSInteger status, NSDictionary *json, NSData *raw, NSError *error) {
        if (status != 200 || ![[json objectForKey:@"ok"] boolValue]) {
            NSString *msg = [json objectForKey:@"error"] ?: error.localizedDescription ?: @"Challenge failed";
            if (completion) completion(NO, msg);
            return;
        }
        NSString *sn = [json objectForKey:@"server_nonce"];
        NSData *pinKey = [pin dataUsingEncoding:NSUTF8StringEncoding];
        NSString *proof = IPSProof(pinKey, @"P", cn, sn);
        NSDictionary *vBody = [NSDictionary dictionaryWithObjectsAndKeys:
            _deviceID ?: @"", @"device_id",
            [[UIDevice currentDevice] name] ?: @"iPad", @"device_name",
            cn, @"client_nonce",
            proof, @"proof",
            nil];
        [self post:@"/api/v1/pair/verify" json:vBody completion:^(NSInteger vStatus, NSDictionary *vJson, NSData *vRaw, NSError *vErr) {
            if (vStatus == 200 && [[vJson objectForKey:@"ok"] boolValue]) {
                NSString *khex = [vJson objectForKey:@"device_key"];
                NSString *tok = [vJson objectForKey:@"session_token"];
                if (khex.length == 64) {
                    self.deviceKeyHex = khex;
                    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
                    [d setObject:khex forKey:kHubDeviceKeyKey];
                    [d synchronize];
                }
                if (tok) self.sessionToken = tok;
                if (completion) completion(YES, nil);
            } else {
                NSString *msg = [vJson objectForKey:@"error"] ?: vErr.localizedDescription ?: @"Verification failed";
                if (completion) completion(NO, msg);
            }
        }];
    }];
}

- (NSURL *)wifiURLForPath:(NSString *)path {
    NSString *base = [NSString stringWithFormat:@"http://%@:%u%@", _wifiHost ?: @"127.0.0.1", _wifiPort, path];
    return [NSURL URLWithString:base];
}

@end
