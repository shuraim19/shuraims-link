#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@interface IPSFramePatch : NSObject
@property (nonatomic, assign) uint64_t sequence;
@property (nonatomic, assign) BOOL isFullFrame;
@property (nonatomic, assign) BOOL isKeyframe;
@property (nonatomic, assign) BOOL isSolidColor;
@property (nonatomic, assign) uint32_t solidBGRX;
@property (nonatomic, assign) uint16_t x;
@property (nonatomic, assign) uint16_t y;
@property (nonatomic, assign) uint16_t w;
@property (nonatomic, assign) uint16_t h;
@property (nonatomic, retain) NSData *bgrxData;
@end

@class StreamClient;

@protocol StreamClientDelegate <NSObject>
- (void)streamClient:(StreamClient *)client didReceiveControl:(NSString *)message;
- (void)streamClient:(StreamClient *)client didReceiveDeviceKey:(NSString *)keyHex;
@end

@interface StreamClient : NSObject

@property (nonatomic, assign) id<StreamClientDelegate> delegate;

- (id)initWithHost:(NSString *)host port:(uint16_t)port;
- (id)initWithListenPort:(uint16_t)port;

@property (nonatomic, copy) NSString *deviceID;
@property (nonatomic, copy) NSData *deviceKey;
@property (nonatomic, copy) NSString *pin;

- (void)start;
- (void)stop;
- (void)sendControl:(NSString *)message;

/// Pops all coalesced dirty tile updates and/or full BGRX frames ready for OpenGL upload on main thread.
- (NSArray *)takePendingPatches:(uint64_t *)latestSequence;

@property (nonatomic, readonly) NSUInteger frameWidth;
@property (nonatomic, readonly) NSUInteger frameHeight;
@property (nonatomic, readonly) BOOL connected;
@property (nonatomic, readonly) BOOL running;
@property (nonatomic, readonly) BOOL hasBaseFrame;
@property (nonatomic, copy) NSString *requestedMode;

@property (nonatomic, readonly) NSUInteger framesReceived;
@property (nonatomic, readonly) NSUInteger framesDecoded;
@property (nonatomic, readonly) NSUInteger framesDropped;
@property (nonatomic, readonly) NSUInteger queueDepth;
@property (nonatomic, readonly) uint64_t bytesReceived;
@property (nonatomic, readonly) double lastDecodeMS;
@property (nonatomic, readonly) double averageDecodeMS;

@end
