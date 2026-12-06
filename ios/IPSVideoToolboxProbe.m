#import "IPSVideoToolboxProbe.h"
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <dlfcn.h>

typedef OSStatus (*VTCreateDescFn)(CFAllocatorRef, CFStringRef, int32_t, int32_t, CFDictionaryRef, CMFormatDescriptionRef *);
typedef OSStatus (*VTSessCreateFn)(CFAllocatorRef, CMVideoFormatDescriptionRef, CFDictionaryRef, CFDictionaryRef, const void *, void **);
typedef void (*VTSessInvalidateFn)(void *);

@implementation IPSVideoToolboxProbe

+ (NSString *)probeHardwareH264Capabilities {
    void *vt = dlopen("/System/Library/Frameworks/VideoToolbox.framework/VideoToolbox", RTLD_LAZY);
    if (!vt) {
        return @"VideoToolbox unavailable (iOS < 8 runtime); Retina uses NEON JPEG + Zlib tiles.";
    }
    VTSessCreateFn createFn = (VTSessCreateFn)dlsym(vt, "VTDecompressionSessionCreate");
    VTSessInvalidateFn invFn = (VTSessInvalidateFn)dlsym(vt, "VTDecompressionSessionInvalidate");
    CFStringRef *reqHWKey = (CFStringRef *)dlsym(vt, "kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder");
    if (!createFn || !invFn) {
        dlclose(vt);
        return @"VTDecompressionSession symbols unavailable; retaining Retina JPEG/Zlib tiles.";
    }

    // Minimal valid High Profile Level 4.1 / 5.0 AVC1 parameter sets probe helper
    // Note: H.264 4:2:0 Level 4.1 hardware limits on A6X cap at 1920x1080; 2048x1536 uses Tile Zlib/JPEG 4:4:4
    NSMutableString *rep = [NSMutableString stringWithString:@"VT Runtime Present; "];
    const int widths[4]  = {1024, 1280, 1536, 2048};
    const int heights[4] = {768,  960,  1152, 1536};
    for (int i = 0; i < 4; i++) {
        CMVideoFormatDescriptionRef desc = NULL;
        OSStatus st = CMVideoFormatDescriptionCreate(kCFAllocatorDefault, kCMVideoCodecType_H264, widths[i], heights[i], NULL, &desc);
        if (st == noErr && desc) {
            NSDictionary *spec = reqHWKey ? [NSDictionary dictionaryWithObject:[NSNumber numberWithBool:YES] forKey:(id)(*reqHWKey)] : nil;
            void *sess = NULL;
            OSStatus cr = createFn(kCFAllocatorDefault, desc, (CFDictionaryRef)spec, NULL, NULL, &sess);
            if (cr == noErr && sess) {
                invFn(sess);
                CFRelease(sess);
                [rep appendFormat:@"%dx%d:OK ", widths[i], heights[i]];
            } else {
                [rep appendFormat:@"%dx%d:NO(%d) ", widths[i], heights[i], (int)cr];
            }
            CFRelease(desc);
        } else {
            [rep appendFormat:@"%dx%d:DescErr ", widths[i], heights[i]];
        }
    }
    dlclose(vt);
    return rep;
}

@end
