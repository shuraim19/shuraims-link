#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@interface TurboDecoder : NSObject

- (id)initWithPoolSize:(NSUInteger)count;

/// Legacy CGImage decode path (kept for fallback compatibility).
- (CGImageRef)decode:(NSData *)jpeg;

/// Decodes JPEG directly into reusable mutable BGRX byte buffer for zero-overhead OpenGL ES upload.
- (BOOL)decode:(NSData *)jpeg intoMutableData:(NSMutableData *)outBGRX outWidth:(NSUInteger *)outW outHeight:(NSUInteger *)outH;

@end
