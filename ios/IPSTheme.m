#import "IPSTheme.h"
#import <QuartzCore/QuartzCore.h>
#import <CommonCrypto/CommonDigest.h>

@implementation IPSTheme

+ (UIColor *)bgPrimary    { return [RoyalTheme bgIvory]; }
+ (UIColor *)bgCard       { return [RoyalTheme bgGlassFill]; }
+ (UIColor *)bgElevated   { return [RoyalTheme bgChampagne]; }
+ (UIColor *)borderSubtle { return [RoyalTheme borderGold]; }
+ (UIColor *)textPrimary  { return [RoyalTheme textPrimary]; }
+ (UIColor *)textSecondary{ return [RoyalTheme textSecondary]; }
+ (UIColor *)accentBlue   { return [RoyalTheme accentGold]; }
+ (UIColor *)accentCyan   { return [RoyalTheme accentGoldDeep]; }
+ (UIColor *)accentGreen  { return [RoyalTheme statusConnected]; }
+ (UIColor *)accentAmber  { return [RoyalTheme statusWarning]; }
+ (UIColor *)accentRed    { return [RoyalTheme statusDanger]; }
+ (UIColor *)accentPurple { return [RoyalTheme accentChampagne]; }

+ (UIView *)cardWithFrame:(CGRect)frame {
    RoyalGlassView *v = [[RoyalGlassView alloc] initWithFrame:frame style:RoyalGlassStyleCard];
    return [v autorelease];
}

+ (UIButton *)buttonWithTitle:(NSString *)title color:(UIColor *)color frame:(CGRect)frame {
    if ([color isEqual:[RoyalTheme statusDanger]]) {
        return [RoyalButton buttonWithTitle:title style:RoyalButtonStyleDanger frame:frame];
    }
    if ([color isEqual:[RoyalTheme accentGold]] || [color isEqual:[RoyalTheme accentGoldDeep]] || [color isEqual:[RoyalTheme statusConnected]]) {
        return [RoyalButton buttonWithTitle:title style:RoyalButtonStylePrimaryGold frame:frame];
    }
    if ([color isEqual:[RoyalTheme bgEspresso]] || [color isEqual:[RoyalTheme bgWalnut]]) {
        return [RoyalButton buttonWithTitle:title style:RoyalButtonStyleEspresso frame:frame];
    }
    return [RoyalButton buttonWithTitle:title style:RoyalButtonStyleGlass frame:frame];
}

+ (UILabel *)labelWithFrame:(CGRect)frame fontSize:(CGFloat)size bold:(BOOL)bold color:(UIColor *)color {
    UIFont *f = bold ? [RoyalTheme fontUISemibold:size] : [RoyalTheme fontUIRegular:size];
    return [RoyalTheme labelWithFrame:frame font:f color:color];
}

+ (UITextField *)textFieldWithFrame:(CGRect)frame placeholder:(NSString *)placeholder {
    return [RoyalTheme textFieldWithFrame:frame placeholder:placeholder];
}

+ (NSString *)sha256Hex:(NSData *)data {
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", hash[i]];
    }
    return hex;
}

+ (NSString *)base64Encode:(NSData *)data {
    if (!data || data.length == 0) return @"";
    static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const uint8_t *in = (const uint8_t *)data.bytes;
    NSUInteger len = data.length;
    NSMutableString *out = [NSMutableString stringWithCapacity:((len + 2) / 3) * 4];
    for (NSUInteger i = 0; i < len; i += 3) {
        uint32_t v = ((uint32_t)in[i]) << 16;
        if (i + 1 < len) v |= ((uint32_t)in[i + 1]) << 8;
        if (i + 2 < len) v |= (uint32_t)in[i + 2];
        [out appendFormat:@"%c", tbl[(v >> 18) & 0x3F]];
        [out appendFormat:@"%c", tbl[(v >> 12) & 0x3F]];
        [out appendFormat:@"%c", (i + 1 < len) ? tbl[(v >> 6) & 0x3F] : '='];
        [out appendFormat:@"%c", (i + 2 < len) ? tbl[v & 0x3F] : '='];
    }
    return out;
}

+ (NSData *)base64Decode:(NSString *)str {
    if (!str || str.length == 0) return [NSData data];
    static int8_t table[256];
    static BOOL ready = NO;
    if (!ready) {
        memset(table, -1, sizeof(table));
        const char *alpha = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        for (int i = 0; i < 64; i++) table[(uint8_t)alpha[i]] = (int8_t)i;
        ready = YES;
    }
    const char *s = [str UTF8String];
    size_t len = strlen(s);
    NSMutableData *out = [NSMutableData dataWithCapacity:(len * 3) / 4];
    uint32_t acc = 0;
    int bits = 0;
    for (size_t i = 0; i < len; i++) {
        if (s[i] == '=' || s[i] == '\n' || s[i] == '\r') continue;
        int8_t v = table[(uint8_t)s[i]];
        if (v < 0) continue;
        acc = (acc << 6) | (uint32_t)v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            uint8_t b = (uint8_t)((acc >> bits) & 0xFF);
            [out appendBytes:&b length:1];
        }
    }
    return out;
}

+ (NSString *)formatBytes:(uint64_t)bytes {
    if (bytes < 1024ULL) return [NSString stringWithFormat:@"%llu B", (unsigned long long)bytes];
    if (bytes < 1024ULL * 1024ULL) return [NSString stringWithFormat:@"%.1f KB", bytes / 1024.0];
    if (bytes < 1024ULL * 1024ULL * 1024ULL) return [NSString stringWithFormat:@"%.1f MB", bytes / (1024.0 * 1024.0)];
    return [NSString stringWithFormat:@"%.2f GB", bytes / (1024.0 * 1024.0 * 1024.0)];
}

+ (NSString *)documentsPath:(NSString *)filename {
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *docs = [dirs objectAtIndex:0];
    return filename ? [docs stringByAppendingPathComponent:filename] : docs;
}

@end
