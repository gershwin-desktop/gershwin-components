/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLRender.h"
#import "PLEdits.h"
#include <math.h>

@implementation PLBitmap

- (instancetype)initWithWidth:(NSUInteger)width height:(NSUInteger)height
{
    self = [super init];
    if (self) {
        _width = MAX((NSUInteger)1, width);
        _height = MAX((NSUInteger)1, height);
        _data = [NSMutableData dataWithLength:_width * _height * 4];
    }
    return self;
}

- (uint8_t *)pixels
{
    return [_data mutableBytes];
}

- (uint32_t)pixelAtX:(NSUInteger)x y:(NSUInteger)y
{
    const uint8_t *p = [self pixels] + (y * _width + x) * 4;
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

- (void)setPixel:(uint32_t)rgba atX:(NSUInteger)x y:(NSUInteger)y
{
    uint8_t *p = [self pixels] + (y * _width + x) * 4;
    p[0] = (rgba >> 24) & 0xff;
    p[1] = (rgba >> 16) & 0xff;
    p[2] = (rgba >> 8) & 0xff;
    p[3] = rgba & 0xff;
}

@end

/// An affine map: x' = a x + c y + tx, y' = b x + d y + ty.
typedef struct {
    double a, b, c, d, tx, ty;
} PLAffine;

static PLAffine affineConcat(PLAffine first, PLAffine then)
{
    // Applies FIRST, then THEN
    PLAffine r;
    r.a = then.a * first.a + then.c * first.b;
    r.b = then.b * first.a + then.d * first.b;
    r.c = then.a * first.c + then.c * first.d;
    r.d = then.b * first.c + then.d * first.d;
    r.tx = then.a * first.tx + then.c * first.ty + then.tx;
    r.ty = then.b * first.tx + then.d * first.ty + then.ty;
    return r;
}

static PLAffine affineMake(double a, double b, double c, double d, double tx, double ty)
{
    PLAffine r = {a, b, c, d, tx, ty};
    return r;
}

PLBitmap *PLBitmapOriented(PLBitmap *bitmap, NSInteger orientation)
{
    if (orientation < 2 || orientation > 8) {
        return bitmap;
    }
    NSUInteger w = bitmap.width;
    NSUInteger h = bitmap.height;
    // Orientations 5 to 8 lie on their side: width and height swap
    BOOL swaps = orientation >= 5;
    PLBitmap *out = [[PLBitmap alloc] initWithWidth:swaps ? h : w height:swaps ? w : h];
    const uint32_t *src = (const uint32_t *)[bitmap pixels];
    uint32_t *dst = (uint32_t *)[out pixels];
    NSUInteger ow = out.width;
    NSUInteger x, y;
    for (y = 0; y < h; y++) {
        for (x = 0; x < w; x++) {
            NSUInteger u = 0, v = 0;
            switch (orientation) {
            case 2: u = w - 1 - x; v = y; break;             // mirrored
            case 3: u = w - 1 - x; v = h - 1 - y; break;     // upside down
            case 4: u = x; v = h - 1 - y; break;             // mirrored upside down
            case 5: u = y; v = x; break;                     // mirrored, on its side
            case 6: u = h - 1 - y; v = x; break;             // a quarter turn clockwise
            case 7: u = h - 1 - y; v = w - 1 - x; break;     // mirrored, the other side
            case 8: u = y; v = w - 1 - x; break;             // a quarter turn anticlockwise
            default: break;
            }
            dst[v * ow + u] = src[y * w + x];
        }
    }
    return out;
}

double PLStraightenZoom(double width, double height, double degrees)
{
    double a = fabs(degrees) * M_PI / 180.0;
    if (a == 0 || width <= 0 || height <= 0) {
        return 1;
    }
    double c = cos(a);
    double s = sin(a);
    // The frame turned back into the picture must fit inside it
    return MAX((width * c + height * s) / width, (width * s + height * c) / height);
}

NSSize PLFitSize(NSSize size, NSUInteger maxSide)
{
    if (maxSide == 0 || (size.width <= maxSide && size.height <= maxSide)) {
        return NSMakeSize(MAX(1, round(size.width)), MAX(1, round(size.height)));
    }
    double scale = (double)maxSide / MAX(size.width, size.height);
    return NSMakeSize(MAX(1, round(size.width * scale)), MAX(1, round(size.height * scale)));
}

/// BITMAP made FACTOR times smaller, each pixel the average of the
/// square it stands for; sampling a much larger picture pixel by pixel
/// would alias.
static PLBitmap *reduced(PLBitmap *bitmap, NSUInteger factor)
{
    NSUInteger w = MAX((NSUInteger)1, bitmap.width / factor);
    NSUInteger h = MAX((NSUInteger)1, bitmap.height / factor);
    PLBitmap *out = [[PLBitmap alloc] initWithWidth:w height:h];
    const uint8_t *src = [bitmap pixels];
    uint8_t *dst = [out pixels];
    NSUInteger sw = bitmap.width;
    NSUInteger x, y, i, j, k;
    for (y = 0; y < h; y++) {
        for (x = 0; x < w; x++) {
            unsigned long sum[4] = {0, 0, 0, 0};
            NSUInteger n = 0;
            for (j = 0; j < factor && y * factor + j < bitmap.height; j++) {
                const uint8_t *row = src + ((y * factor + j) * sw + x * factor) * 4;
                for (i = 0; i < factor && x * factor + i < sw; i++) {
                    for (k = 0; k < 4; k++) {
                        sum[k] += row[i * 4 + k];
                    }
                    n++;
                }
            }
            uint8_t *p = dst + (y * w + x) * 4;
            for (k = 0; k < 4; k++) {
                p[k] = (uint8_t)(sum[k] / MAX((NSUInteger)1, n));
            }
        }
    }
    return out;
}

static inline void sampleBilinear(const uint8_t *src, NSInteger w, NSInteger h, double x, double y, uint8_t *out)
{
    // Pixel centers lie at half steps
    x -= 0.5;
    y -= 0.5;
    if (x < 0) {
        x = 0;
    }
    if (y < 0) {
        y = 0;
    }
    if (x > w - 1) {
        x = w - 1;
    }
    if (y > h - 1) {
        y = h - 1;
    }
    NSInteger x0 = (NSInteger)x;
    NSInteger y0 = (NSInteger)y;
    NSInteger x1 = MIN(x0 + 1, w - 1);
    NSInteger y1 = MIN(y0 + 1, h - 1);
    double fx = x - x0;
    double fy = y - y0;
    const uint8_t *p00 = src + (y0 * w + x0) * 4;
    const uint8_t *p10 = src + (y0 * w + x1) * 4;
    const uint8_t *p01 = src + (y1 * w + x0) * 4;
    const uint8_t *p11 = src + (y1 * w + x1) * 4;
    int k;
    for (k = 0; k < 4; k++) {
        double top = p00[k] + (p10[k] - p00[k]) * fx;
        double bottom = p01[k] + (p11[k] - p01[k]) * fx;
        out[k] = (uint8_t)lround(top + (bottom - top) * fy);
    }
}

PLBitmap *PLBitmapRender(PLBitmap *bitmap, PLEdits *edits, NSUInteger maxSide)
{
    edits = edits ?: [PLEdits edits];
    double sw = bitmap.width;
    double sh = bitmap.height;
    NSInteger turns = edits.quarterTurns;
    double tw = (turns % 2) ? sh : sw;
    double th = (turns % 2) ? sw : sh;
    NSRect crop = edits.crop;
    NSSize full = [edits outputSizeForSourceSize:NSMakeSize(sw, sh)];
    NSSize size = PLFitSize(full, maxSide);
    NSUInteger ow = (NSUInteger)size.width;
    NSUInteger oh = (NSUInteger)size.height;

    // From an output pixel to the turned, straightened picture
    PLAffine toTurned = affineMake(NSWidth(crop) * tw / ow, 0, 0, NSHeight(crop) * th / oh,
                                   NSMinX(crop) * tw, NSMinY(crop) * th);
    // Straightening turns about the middle and enlarges by ZOOM; going
    // back means turning the other way and making smaller.  Rows run
    // down, so a positive angle turns clockwise on screen.
    double angle = edits.straighten * M_PI / 180.0;
    double zoom = PLStraightenZoom(tw, th, edits.straighten);
    double ca = cos(-angle) / zoom;
    double sa = sin(-angle) / zoom;
    PLAffine unstraighten = affineMake(1, 0, 0, 1, -tw / 2, -th / 2);
    unstraighten = affineConcat(unstraighten, affineMake(ca, sa, -sa, ca, 0, 0));
    unstraighten = affineConcat(unstraighten, affineMake(1, 0, 0, 1, tw / 2, th / 2));
    // From the turned picture back to the source
    PLAffine unturn;
    switch (turns) {
    case 1:
        unturn = affineMake(0, -1, 1, 0, 0, sh);    // x = v, y = H - u
        break;
    case 2:
        unturn = affineMake(-1, 0, 0, -1, sw, sh);  // x = W - u, y = H - v
        break;
    case 3:
        unturn = affineMake(0, 1, -1, 0, sw, 0);    // x = W - v, y = u
        break;
    default:
        unturn = affineMake(1, 0, 0, 1, 0, 0);
        break;
    }
    PLAffine m = affineConcat(affineConcat(toTurned, unstraighten), unturn);

    // Source pixels per output pixel: far apart, the source is reduced
    // first, so every source pixel counts
    double step = MAX(sqrt(m.a * m.a + m.b * m.b), sqrt(m.c * m.c + m.d * m.d));
    PLBitmap *src = bitmap;
    if (step >= 2) {
        NSUInteger factor = (NSUInteger)floor(step);
        src = reduced(bitmap, factor);
        double fx = (double)src.width / sw;
        double fy = (double)src.height / sh;
        m = affineConcat(m, affineMake(fx, 0, 0, fy, 0, 0));
    }

    PLBitmap *out = [[PLBitmap alloc] initWithWidth:ow height:oh];
    const uint8_t *sp = [src pixels];
    uint8_t *dp = [out pixels];
    NSInteger w = (NSInteger)src.width;
    NSInteger h = (NSInteger)src.height;
    NSUInteger x, y;
    for (y = 0; y < oh; y++) {
        double cy = y + 0.5;
        for (x = 0; x < ow; x++) {
            double cx = x + 0.5;
            double px = m.a * cx + m.c * cy + m.tx;
            double py = m.b * cx + m.d * cy + m.ty;
            sampleBilinear(sp, w, h, px, py, dp + (y * ow + x) * 4);
        }
    }
    if ([edits hasAdjustments]) {
        PLBitmapAdjust(out, edits.brightness, edits.contrast, edits.saturation);
    }
    return out;
}

void PLBitmapAdjust(PLBitmap *bitmap, double brightness, double contrast, double saturation)
{
    // Brightness and contrast act on each channel alike: one table
    uint8_t table[256];
    double gain = pow(2.0, contrast);
    double lift = brightness * 96.0;
    int i;
    for (i = 0; i < 256; i++) {
        double v = (i - 127.5) * gain + 127.5 + lift;
        table[i] = (uint8_t)MAX(0, MIN(255, lround(v)));
    }
    double keep = 1.0 + saturation;
    uint8_t *p = [bitmap pixels];
    NSUInteger n = bitmap.width * bitmap.height;
    NSUInteger k;
    for (k = 0; k < n; k++, p += 4) {
        double r = table[p[0]];
        double g = table[p[1]];
        double b = table[p[2]];
        if (keep != 1.0) {
            double luma = 0.299 * r + 0.587 * g + 0.114 * b;
            r = luma + (r - luma) * keep;
            g = luma + (g - luma) * keep;
            b = luma + (b - luma) * keep;
        }
        p[0] = (uint8_t)MAX(0, MIN(255, lround(r)));
        p[1] = (uint8_t)MAX(0, MIN(255, lround(g)));
        p[2] = (uint8_t)MAX(0, MIN(255, lround(b)));
    }
}
