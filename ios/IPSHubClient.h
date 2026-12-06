#import <Foundation/Foundation.h>

extern NSString * const IPSHubStatusChangedNotification;

typedef void (^IPSHubCompletion)(NSInteger status, NSDictionary *json, NSData *rawData, NSError *error);

/// Dual-transport authenticated Hub API client:
///  1. Pure USB Bridge: listens on 127.0.0.1:8768 for Mac `link_hub.py` via `iproxy 18768 8768`.
///  2. Authenticated Wi-Fi HTTP: falls back to `http://<host>:8767` with HMAC-SHA256 headers.
@interface IPSHubClient : NSObject

+ (IPSHubClient *)shared;

@property (nonatomic, copy) NSString *deviceID;
@property (nonatomic, copy) NSString *deviceKeyHex;
@property (nonatomic, copy) NSString *sessionToken;
@property (nonatomic, copy) NSString *wifiHost;
@property (nonatomic, assign) uint16_t wifiPort;
@property (nonatomic, readonly) BOOL usbConnected;
@property (nonatomic, readonly) NSString *hostName;
@property (nonatomic, readonly) NSString *transportLabel;

- (void)start;
- (void)stop;

- (void)get:(NSString *)path completion:(IPSHubCompletion)completion;
- (void)post:(NSString *)path json:(NSDictionary *)body completion:(IPSHubCompletion)completion;
- (void)requestMethod:(NSString *)method
                 path:(NSString *)path
              headers:(NSDictionary *)extraHeaders
                 body:(NSData *)body
           completion:(IPSHubCompletion)completion;

/// Authenticated Wi-Fi PIN pairing
- (void)pairWithPin:(NSString *)pin completion:(void (^)(BOOL ok, NSString *errorMsg))completion;

/// Builds signed URL + headers for streaming/media players
- (NSURL *)wifiURLForPath:(NSString *)path;

@end
