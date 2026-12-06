#import <UIKit/UIKit.h>

@interface IPSGLCanvas : UIView

@property (nonatomic, readonly) NSUInteger textureWidth;
@property (nonatomic, readonly) NSUInteger textureHeight;
@property (nonatomic, readonly) CGRect videoRectInPoints;
@property (nonatomic, readonly) BOOL ready;
@property (nonatomic, readonly) BOOL hasValidBaseFrame;

- (BOOL)setupGL;
- (BOOL)configureTextureWidth:(NSUInteger)width height:(NSUInteger)height;
- (void)uploadFullBGRX:(const void *)bytes width:(NSUInteger)width height:(NSUInteger)height;
- (void)uploadTileBGRX:(const void *)bytes x:(NSUInteger)x y:(NSUInteger)y width:(NSUInteger)w height:(NSUInteger)h;
- (void)uploadTileBGRX:(const void *)bytes x:(NSUInteger)x y:(NSUInteger)y width:(NSUInteger)w height:(NSUInteger)h isKeyframe:(BOOL)isKF;
- (void)uploadSolidBGRX:(uint32_t)bgrx x:(NSUInteger)x y:(NSUInteger)y width:(NSUInteger)w height:(NSUInteger)h isKeyframe:(BOOL)isKF;
- (void)markBaseFrameValid;
- (void)renderNow;
- (void)clearToBackground;
- (void)teardown;

@end
