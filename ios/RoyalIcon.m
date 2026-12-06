#import "RoyalIcon.h"
#import <CoreGraphics/CoreGraphics.h>

static NSCache *sIconCache = nil;

@implementation RoyalIcon

+ (void)initialize {
    if (self == [RoyalIcon class] && !sIconCache) {
        sIconCache = [[NSCache alloc] init];
        sIconCache.countLimit = 180;
    }
}

+ (UIImage *)icon:(RoyalIconType)type size:(CGFloat)ptSize color:(UIColor *)color {
    if (ptSize <= 0.0) ptSize = 20.0;
    UIColor *c = color ? color : [UIColor colorWithRed:0.722 green:0.545 blue:0.290 alpha:1.0];

    CGFloat r = 0, g = 0, b = 0, a = 1;
    if ([c respondsToSelector:@selector(getRed:green:blue:alpha:)]) {
        if (![c getRed:&r green:&g blue:&b alpha:&a]) {
            CGFloat w = 0;
            if ([c getWhite:&w alpha:&a]) { r = g = b = w; }
        }
    }
    NSString *key = [NSString stringWithFormat:@"%ld_%.1f_%.2f_%.2f_%.2f_%.2f",
                     (long)type, ptSize, r, g, b, a];
    UIImage *cached = [sIconCache objectForKey:key];
    if (cached) return cached;

    CGFloat scale = [[UIScreen mainScreen] scale];
    if (scale < 1.0) scale = 1.0;

    UIGraphicsBeginImageContextWithOptions(CGSizeMake(ptSize, ptSize), NO, scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) {
        UIGraphicsEndImageContext();
        return nil;
    }

    CGContextSaveGState(ctx);
    CGContextSetStrokeColorWithColor(ctx, c.CGColor);
    CGContextSetFillColorWithColor(ctx, c.CGColor);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);

    CGFloat s = ptSize;
    CGFloat lw = MAX(1.35, s * 0.075);
    CGContextSetLineWidth(ctx, lw);

    [self drawIcon:type inContext:ctx size:s lineWidth:lw];

    CGContextRestoreGState(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    if (img) [sIconCache setObject:img forKey:key];
    return img;
}

+ (UIImageView *)iconView:(RoyalIconType)type size:(CGFloat)ptSize color:(UIColor *)color {
    UIImage *img = [self icon:type size:ptSize color:color];
    UIImageView *iv = [[UIImageView alloc] initWithImage:img];
    iv.frame = CGRectMake(0, 0, ptSize, ptSize);
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.userInteractionEnabled = NO;
    return [iv autorelease];
}

+ (void)strokeRoundedRect:(CGContextRef)ctx rect:(CGRect)rect radius:(CGFloat)rad {
    UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:rad];
    CGContextAddPath(ctx, p.CGPath);
    CGContextStrokePath(ctx);
}

+ (void)drawIcon:(RoyalIconType)type inContext:(CGContextRef)ctx size:(CGFloat)s lineWidth:(CGFloat)lw {
    CGFloat p = s * 0.16;
    CGFloat w = s - 2 * p;

    switch (type) {
        case RoyalIconOverview: {
            CGFloat g = s * 0.10;
            CGFloat cw = (w - g) * 0.5;
            CGFloat r = MAX(2.0, cw * 0.22);
            [self strokeRoundedRect:ctx rect:CGRectMake(p, p, cw, cw) radius:r];
            [self strokeRoundedRect:ctx rect:CGRectMake(p + cw + g, p, cw, cw) radius:r];
            [self strokeRoundedRect:ctx rect:CGRectMake(p, p + cw + g, cw, cw) radius:r];
            [self strokeRoundedRect:ctx rect:CGRectMake(p + cw + g, p + cw + g, cw, cw) radius:r];
            break;
        }
        case RoyalIconDisplay: {
            CGRect screen = CGRectMake(p, p + s * 0.04, w, w * 0.68);
            [self strokeRoundedRect:ctx rect:screen radius:MAX(2.0, s * 0.08)];
            CGFloat baseY = CGRectGetMaxY(screen);
            CGContextMoveToPoint(ctx, s * 0.5, baseY);
            CGContextAddLineToPoint(ctx, s * 0.5, baseY + s * 0.12);
            CGContextMoveToPoint(ctx, s * 0.34, baseY + s * 0.12);
            CGContextAddLineToPoint(ctx, s * 0.66, baseY + s * 0.12);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconDisplayExtend: {
            CGFloat mGap = s * 0.07;
            CGFloat mw = (w - mGap) * 0.5;
            CGFloat mh = w * 0.58;
            CGFloat y = s * 0.22;
            [self strokeRoundedRect:ctx rect:CGRectMake(p, y, mw, mh) radius:2.0];
            [self strokeRoundedRect:ctx rect:CGRectMake(p + mw + mGap, y, mw, mh) radius:2.0];
            CGContextMoveToPoint(ctx, p + mw * 0.3, y + mh + s * 0.09);
            CGContextAddLineToPoint(ctx, p + mw * 0.7, y + mh + s * 0.09);
            CGContextMoveToPoint(ctx, p + mw + mGap + mw * 0.3, y + mh + s * 0.09);
            CGContextAddLineToPoint(ctx, p + mw + mGap + mw * 0.7, y + mh + s * 0.09);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconDisplayMirror: {
            CGFloat bw = w * 0.66;
            CGFloat bh = w * 0.52;
            [self strokeRoundedRect:ctx rect:CGRectMake(p, p + s * 0.04, bw, bh) radius:2.0];
            [self strokeRoundedRect:ctx rect:CGRectMake(p + w * 0.32, p + s * 0.22, bw, bh) radius:2.0];
            break;
        }
        case RoyalIconControlDeck: {
            CGFloat step = w * 0.33;
            CGFloat r = MAX(1.5, lw * 0.85);
            for (int row = 0; row < 3; row++) {
                for (int col = 0; col < 3; col++) {
                    CGFloat cx = p + w * 0.17 + col * step;
                    CGFloat cy = p + w * 0.17 + row * step;
                    CGContextFillEllipseInRect(ctx, CGRectMake(cx - r, cy - r, r * 2, r * 2));
                }
            }
            break;
        }
        case RoyalIconDashboard: {
            [self strokeRoundedRect:ctx rect:CGRectMake(p, p + s * 0.05, w, w * 0.9) radius:MAX(2.0, s * 0.09)];
            CGContextMoveToPoint(ctx, p + w * 0.14, s * 0.56);
            CGContextAddLineToPoint(ctx, p + w * 0.34, s * 0.56);
            CGContextAddLineToPoint(ctx, p + w * 0.44, s * 0.34);
            CGContextAddLineToPoint(ctx, p + w * 0.58, s * 0.68);
            CGContextAddLineToPoint(ctx, p + w * 0.68, s * 0.48);
            CGContextAddLineToPoint(ctx, p + w * 0.86, s * 0.48);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconDevHub: {
            // < / > code brackets
            CGContextMoveToPoint(ctx, s * 0.34, s * 0.32);
            CGContextAddLineToPoint(ctx, s * 0.16, s * 0.50);
            CGContextAddLineToPoint(ctx, s * 0.34, s * 0.68);
            CGContextMoveToPoint(ctx, s * 0.66, s * 0.32);
            CGContextAddLineToPoint(ctx, s * 0.84, s * 0.50);
            CGContextAddLineToPoint(ctx, s * 0.66, s * 0.68);
            CGContextMoveToPoint(ctx, s * 0.55, s * 0.26);
            CGContextAddLineToPoint(ctx, s * 0.45, s * 0.74);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconTerminal: {
            [self strokeRoundedRect:ctx rect:CGRectMake(p, p + s * 0.06, w, w * 0.86) radius:MAX(2.0, s * 0.08)];
            CGContextMoveToPoint(ctx, p + w * 0.22, s * 0.38);
            CGContextAddLineToPoint(ctx, p + w * 0.38, s * 0.50);
            CGContextAddLineToPoint(ctx, p + w * 0.22, s * 0.62);
            CGContextMoveToPoint(ctx, p + w * 0.48, s * 0.62);
            CGContextAddLineToPoint(ctx, p + w * 0.74, s * 0.62);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconNetworkLab: {
            CGFloat cx = s * 0.5, cy = s * 0.68;
            CGFloat rr = MAX(2.0, s * 0.06);
            CGContextFillEllipseInRect(ctx, CGRectMake(cx - rr, cy - rr, rr * 2, rr * 2));
            CGContextAddArc(ctx, cx, cy, s * 0.18, (CGFloat)(-M_PI * 0.78), (CGFloat)(-M_PI * 0.22), 0);
            CGContextStrokePath(ctx);
            CGContextAddArc(ctx, cx, cy, s * 0.32, (CGFloat)(-M_PI * 0.80), (CGFloat)(-M_PI * 0.20), 0);
            CGContextStrokePath(ctx);
            CGContextAddArc(ctx, cx, cy, s * 0.46, (CGFloat)(-M_PI * 0.82), (CGFloat)(-M_PI * 0.18), 0);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconTrackpad: {
            CGRect pad = CGRectMake(p, p + s * 0.06, w, w * 0.86);
            [self strokeRoundedRect:ctx rect:pad radius:MAX(2.0, s * 0.10)];
            CGFloat splitY = pad.origin.y + pad.size.height * 0.72;
            CGContextMoveToPoint(ctx, pad.origin.x + 2, splitY);
            CGContextAddLineToPoint(ctx, CGRectGetMaxX(pad) - 2, splitY);
            CGContextMoveToPoint(ctx, s * 0.5, splitY);
            CGContextAddLineToPoint(ctx, s * 0.5, CGRectGetMaxY(pad) - 2);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconCamera: {
            CGRect body = CGRectMake(p, p + s * 0.12, w, w * 0.72);
            [self strokeRoundedRect:ctx rect:body radius:MAX(2.0, s * 0.09)];
            CGFloat lensR = w * 0.22;
            CGFloat cy = CGRectGetMidY(body);
            CGContextStrokeEllipseInRect(ctx, CGRectMake(s * 0.5 - lensR, cy - lensR, lensR * 2, lensR * 2));
            CGContextMoveToPoint(ctx, s * 0.36, body.origin.y);
            CGContextAddLineToPoint(ctx, s * 0.41, p);
            CGContextAddLineToPoint(ctx, s * 0.59, p);
            CGContextAddLineToPoint(ctx, s * 0.64, body.origin.y);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconCalculator: {
            CGRect box = CGRectMake(p + s * 0.04, p, w - s * 0.08, w);
            [self strokeRoundedRect:ctx rect:box radius:MAX(2.0, s * 0.09)];
            CGFloat barY = box.origin.y + box.size.height * 0.32;
            CGContextMoveToPoint(ctx, box.origin.x + 2, barY);
            CGContextAddLineToPoint(ctx, CGRectGetMaxX(box) - 2, barY);
            CGContextStrokePath(ctx);
            CGFloat r = MAX(1.2, lw * 0.7);
            for (int row = 0; row < 2; row++) {
                for (int col = 0; col < 3; col++) {
                    CGFloat dx = box.origin.x + box.size.width * (0.25 + col * 0.25);
                    CGFloat dy = barY + (CGRectGetMaxY(box) - barY) * (0.34 + row * 0.34);
                    CGContextFillEllipseInRect(ctx, CGRectMake(dx - r, dy - r, r * 2, r * 2));
                }
            }
            break;
        }
        case RoyalIconPomodoro: {
            CGFloat r = w * 0.44;
            CGFloat cx = s * 0.5, cy = s * 0.54;
            CGContextStrokeEllipseInRect(ctx, CGRectMake(cx - r, cy - r, r * 2, r * 2));
            CGContextMoveToPoint(ctx, s * 0.42, p);
            CGContextAddLineToPoint(ctx, s * 0.58, p);
            CGContextMoveToPoint(ctx, cx, cy);
            CGContextAddLineToPoint(ctx, cx, cy - r * 0.58);
            CGContextMoveToPoint(ctx, cx, cy);
            CGContextAddLineToPoint(ctx, cx + r * 0.42, cy);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconLinkMonogram: {
            CGFloat bw = w * 0.62;
            CGFloat r = MAX(3.0, bw * 0.24);
            [self strokeRoundedRect:ctx rect:CGRectMake(p, p, bw, bw) radius:r];
            [self strokeRoundedRect:ctx rect:CGRectMake(p + w - bw, p + w - bw, bw, bw) radius:r];
            CGFloat dr = MAX(1.8, lw * 0.95);
            CGContextFillEllipseInRect(ctx, CGRectMake(s * 0.5 - dr, s * 0.5 - dr, dr * 2, dr * 2));
            break;
        }
        case RoyalIconSoundOn: {
            CGContextMoveToPoint(ctx, s * 0.22, s * 0.40);
            CGContextAddLineToPoint(ctx, s * 0.36, s * 0.40);
            CGContextAddLineToPoint(ctx, s * 0.52, s * 0.24);
            CGContextAddLineToPoint(ctx, s * 0.52, s * 0.76);
            CGContextAddLineToPoint(ctx, s * 0.36, s * 0.60);
            CGContextAddLineToPoint(ctx, s * 0.22, s * 0.60);
            CGContextClosePath(ctx);
            CGContextStrokePath(ctx);
            CGContextAddArc(ctx, s * 0.54, s * 0.50, s * 0.16, (CGFloat)(-M_PI * 0.32), (CGFloat)(M_PI * 0.32), 0);
            CGContextStrokePath(ctx);
            CGContextAddArc(ctx, s * 0.54, s * 0.50, s * 0.29, (CGFloat)(-M_PI * 0.34), (CGFloat)(M_PI * 0.34), 0);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconSoundOff: {
            CGContextMoveToPoint(ctx, s * 0.20, s * 0.40);
            CGContextAddLineToPoint(ctx, s * 0.34, s * 0.40);
            CGContextAddLineToPoint(ctx, s * 0.48, s * 0.26);
            CGContextAddLineToPoint(ctx, s * 0.48, s * 0.74);
            CGContextAddLineToPoint(ctx, s * 0.34, s * 0.60);
            CGContextAddLineToPoint(ctx, s * 0.20, s * 0.60);
            CGContextClosePath(ctx);
            CGContextStrokePath(ctx);
            CGContextMoveToPoint(ctx, s * 0.62, s * 0.38);
            CGContextAddLineToPoint(ctx, s * 0.82, s * 0.62);
            CGContextMoveToPoint(ctx, s * 0.82, s * 0.38);
            CGContextAddLineToPoint(ctx, s * 0.62, s * 0.62);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconMenu: {
            for (int i = 0; i < 3; i++) {
                CGFloat y = s * (0.28 + i * 0.22);
                CGContextMoveToPoint(ctx, s * 0.20, y);
                CGContextAddLineToPoint(ctx, s * 0.80, y);
            }
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconClose: {
            CGContextMoveToPoint(ctx, s * 0.26, s * 0.26);
            CGContextAddLineToPoint(ctx, s * 0.74, s * 0.74);
            CGContextMoveToPoint(ctx, s * 0.74, s * 0.26);
            CGContextAddLineToPoint(ctx, s * 0.26, s * 0.74);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconRefresh: {
            CGFloat cx = s * 0.5, cy = s * 0.5, r = s * 0.30;
            CGContextAddArc(ctx, cx, cy, r, (CGFloat)(-M_PI * 0.25), (CGFloat)(M_PI * 1.35), 0);
            CGContextStrokePath(ctx);
            CGContextMoveToPoint(ctx, cx + r * 0.75, cy - r * 0.85);
            CGContextAddLineToPoint(ctx, cx + r * 0.82, cy - r * 0.22);
            CGContextAddLineToPoint(ctx, cx + r * 0.25, cy - r * 0.36);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconExpand: {
            CGContextMoveToPoint(ctx, s * 0.56, s * 0.20);
            CGContextAddLineToPoint(ctx, s * 0.80, s * 0.20);
            CGContextAddLineToPoint(ctx, s * 0.80, s * 0.44);
            CGContextMoveToPoint(ctx, s * 0.80, s * 0.20);
            CGContextAddLineToPoint(ctx, s * 0.55, s * 0.45);
            CGContextMoveToPoint(ctx, s * 0.44, s * 0.80);
            CGContextAddLineToPoint(ctx, s * 0.20, s * 0.80);
            CGContextAddLineToPoint(ctx, s * 0.20, s * 0.56);
            CGContextMoveToPoint(ctx, s * 0.20, s * 0.80);
            CGContextAddLineToPoint(ctx, s * 0.45, s * 0.55);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconChevronRight: {
            CGContextMoveToPoint(ctx, s * 0.36, s * 0.24);
            CGContextAddLineToPoint(ctx, s * 0.66, s * 0.50);
            CGContextAddLineToPoint(ctx, s * 0.36, s * 0.76);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconPlus: {
            CGContextMoveToPoint(ctx, s * 0.50, s * 0.22);
            CGContextAddLineToPoint(ctx, s * 0.50, s * 0.78);
            CGContextMoveToPoint(ctx, s * 0.22, s * 0.50);
            CGContextAddLineToPoint(ctx, s * 0.78, s * 0.50);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconPower: {
            CGFloat cx = s * 0.5, cy = s * 0.52, r = s * 0.30;
            CGContextAddArc(ctx, cx, cy, r, (CGFloat)(-M_PI * 0.28), (CGFloat)(M_PI * 1.28), 0);
            CGContextStrokePath(ctx);
            CGContextMoveToPoint(ctx, cx, s * 0.16);
            CGContextAddLineToPoint(ctx, cx, cy);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconPlayPause: {
            CGContextMoveToPoint(ctx, s * 0.24, s * 0.26);
            CGContextAddLineToPoint(ctx, s * 0.50, s * 0.50);
            CGContextAddLineToPoint(ctx, s * 0.24, s * 0.74);
            CGContextClosePath(ctx);
            CGContextFillPath(ctx);
            CGContextMoveToPoint(ctx, s * 0.62, s * 0.28);
            CGContextAddLineToPoint(ctx, s * 0.62, s * 0.72);
            CGContextMoveToPoint(ctx, s * 0.78, s * 0.28);
            CGContextAddLineToPoint(ctx, s * 0.78, s * 0.72);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconReset: {
            CGFloat cx = s * 0.5, cy = s * 0.5, r = s * 0.30;
            CGContextAddArc(ctx, cx, cy, r, (CGFloat)(M_PI * 1.25), (CGFloat)(-M_PI * 0.35), 1);
            CGContextStrokePath(ctx);
            CGContextMoveToPoint(ctx, cx - r * 0.76, cy - r * 0.85);
            CGContextAddLineToPoint(ctx, cx - r * 0.82, cy - r * 0.22);
            CGContextAddLineToPoint(ctx, cx - r * 0.25, cy - r * 0.36);
            CGContextStrokePath(ctx);
            break;
        }
        case RoyalIconSpotify: {
            CGFloat cx = s * 0.5, cy = s * 0.5, r = w * 0.48;
            CGContextStrokeEllipseInRect(ctx, CGRectMake(cx - r, cy - r, r * 2.0, r * 2.0));
            CGFloat ar1 = r * 0.68;
            CGContextMoveToPoint(ctx, cx - ar1 * 0.84, cy - r * 0.16);
            CGContextAddQuadCurveToPoint(ctx, cx, cy - r * 0.38, cx + ar1 * 0.88, cy - r * 0.08);
            CGFloat ar2 = r * 0.54;
            CGContextMoveToPoint(ctx, cx - ar2 * 0.82, cy + r * 0.10);
            CGContextAddQuadCurveToPoint(ctx, cx, cy - r * 0.10, cx + ar2 * 0.82, cy + r * 0.16);
            CGFloat ar3 = r * 0.40;
            CGContextMoveToPoint(ctx, cx - ar3 * 0.76, cy + r * 0.34);
            CGContextAddQuadCurveToPoint(ctx, cx, cy + r * 0.18, cx + ar3 * 0.76, cy + r * 0.39);
            CGContextStrokePath(ctx);
            break;
        }
    }
}

@end
