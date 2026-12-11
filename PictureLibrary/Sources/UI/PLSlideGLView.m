/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSlideViews.h"
#import "PLRender.h"
#import "AppearanceMetrics.h"
#import <AppKit/NSOpenGL.h>
#include <GL/gl.h>
#include <GL/glx.h>
#include <string.h>

/// The help line's distance from the bottom of the screen, and the room
/// around its text, in pixels.
static const CGFloat kOverlayBottom = 48;
static const CGFloat kOverlayPadX = 18;
static const CGFloat kOverlayPadY = 9;
static const CGFloat kOverlayRadius = 9;
static const CGFloat kOverlayOpacity = 0.78;

/// A picture on the graphics card, and how much of the texture it fills
/// (less than all when it had to be padded to a power of two).
@interface PLSlideTexture : NSObject
@property (nonatomic, assign) GLuint name;
@property (nonatomic, assign) GLfloat maxS;
@property (nonatomic, assign) GLfloat maxT;
@property (nonatomic, assign) NSUInteger width;
@property (nonatomic, assign) NSUInteger height;
@end

@implementation PLSlideTexture
@end

static NSUInteger powerOfTwoAtLeast(NSUInteger n)
{
    NSUInteger p = 1;
    while (p < n) {
        p <<= 1;
    }
    return p;
}

static BOOL hasExtension(const char *list, const char *name)
{
    if (list == NULL) {
        return NO;
    }
    size_t length = strlen(name);
    const char *p = list;
    while ((p = strstr(p, name)) != NULL) {
        if ((p == list || p[-1] == ' ') && (p[length] == ' ' || p[length] == '\0')) {
            return YES;
        }
        p += length;
    }
    return NO;
}

typedef void (*PLSwapIntervalEXT)(Display *display, GLXDrawable drawable, int interval);
typedef int (*PLSwapIntervalMESA)(unsigned int interval);
typedef int (*PLSwapIntervalSGI)(int interval);

// Waiting for the screen's refresh before each new frame shows keeps the
// motion from tearing.  NSOpenGLContext's swap interval is not
// implemented by GNUstep, so it is asked of GLX directly, by whichever
// extension the driver has.
static void askForVerticalSync(void)
{
    Display *display = glXGetCurrentDisplay();
    GLXDrawable drawable = glXGetCurrentDrawable();
    if (display == NULL || drawable == 0) {
        return;
    }
    const char *extensions = glXQueryExtensionsString(display, DefaultScreen(display));
    if (hasExtension(extensions, "GLX_EXT_swap_control")) {
        PLSwapIntervalEXT f = (PLSwapIntervalEXT)glXGetProcAddressARB((const GLubyte *)"glXSwapIntervalEXT");
        if (f) {
            f(display, drawable, 1);
            return;
        }
    }
    if (hasExtension(extensions, "GLX_MESA_swap_control")) {
        PLSwapIntervalMESA f = (PLSwapIntervalMESA)glXGetProcAddressARB((const GLubyte *)"glXSwapIntervalMESA");
        if (f && f(1) == 0) {
            return;
        }
    }
    if (hasExtension(extensions, "GLX_SGI_swap_control")) {
        PLSwapIntervalSGI f = (PLSwapIntervalSGI)glXGetProcAddressARB((const GLubyte *)"glXSwapIntervalSGI");
        if (f) {
            f(1);
        }
    }
}

/// How much of a rounded rectangle W x H covers the pixel X, Y: the
/// corners are smoothed over a pixel.
static double roundedCoverage(NSUInteger x, NSUInteger y, NSUInteger w, NSUInteger h, double radius)
{
    double px = x + 0.5;
    double py = y + 0.5;
    double cx = MIN(MAX(px, radius), w - radius);
    double cy = MIN(MAX(py, radius), h - radius);
    double d = sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy));
    return MIN(1, MAX(0, radius - d + 0.5));
}

/// TEXT white on a dark rounded box, as RGBA pixels with the box's
/// translucency in the alpha.
static PLBitmap *overlayBitmap(NSString *text)
{
    NSDictionary *attrs = @{NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_13,
                            NSForegroundColorAttributeName: [NSColor whiteColor]};
    NSSize textSize = [text sizeWithAttributes:attrs];
    NSInteger w = (NSInteger)ceil(textSize.width + 2 * kOverlayPadX);
    NSInteger h = (NSInteger)ceil(textSize.height + 2 * kOverlayPadY);
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(w, h)];
    [image lockFocus];
    // Opaque everywhere; the rounding and translucency are made below,
    // so it does not matter how the backend stores alpha
    [[NSColor colorWithCalibratedWhite:0.12 alpha:1] set];
    NSRectFill(NSMakeRect(0, 0, w, h));
    [text drawAtPoint:NSMakePoint(kOverlayPadX, kOverlayPadY) withAttributes:attrs];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0, 0, w, h)];
    [image unlockFocus];
    if (rep == nil || [rep pixelsWide] < w || [rep pixelsHigh] < h) {
        return nil;
    }

    PLBitmap *bitmap = [[PLBitmap alloc] initWithWidth:(NSUInteger)w height:(NSUInteger)h];
    const unsigned char *src = [rep bitmapData];
    NSInteger stride = [rep bytesPerRow];
    NSInteger spp = [rep samplesPerPixel];
    if (src == NULL || spp < 3 || [rep bitsPerSample] != 8 || [rep isPlanar]) {
        return nil;
    }
    uint8_t *dst = [bitmap pixels];
    for (NSInteger y = 0; y < h; y++) {
        for (NSInteger x = 0; x < w; x++) {
            const unsigned char *s = src + y * stride + x * spp;
            uint8_t *d = dst + (y * w + x) * 4;
            d[0] = s[0];
            d[1] = s[1];
            d[2] = s[2];
            d[3] = (uint8_t)lround(255 * kOverlayOpacity
                                   * roundedCoverage((NSUInteger)x, (NSUInteger)y, (NSUInteger)w, (NSUInteger)h,
                                                     kOverlayRadius));
        }
    }
    return bitmap;
}

@implementation PLSlideGLView {
    BOOL _ready;
    BOOL _powerOfTwoOnly;
    GLint _maxTextureSide;
    NSMutableDictionary *_textures;
    PLSlideTexture *_overlay;
    NSString *_overlayText;
    // The frame drawn last, drawn again when the window is uncovered
    PLSlideLayer _layers[4];
    NSUInteger _layerCount;
    double _overlayAlpha;
}

@synthesize slideDelegate = _slideDelegate;

+ (instancetype)viewWithFrame:(NSRect)frame
{
    NSOpenGLPixelFormatAttribute attrs[] = {
        NSOpenGLPFADoubleBuffer,
        NSOpenGLPFAColorSize, 24,
        0
    };
    NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes:attrs];
    if (format == nil) {
        return nil;
    }
    // A context that cannot be made means no OpenGL on this display
    NSOpenGLContext *probe = [[NSOpenGLContext alloc] initWithFormat:format shareContext:nil];
    if (probe == nil) {
        return nil;
    }
    probe = nil;
    return [[self alloc] initWithFrame:frame pixelFormat:format];
}

- (instancetype)initWithFrame:(NSRect)frame pixelFormat:(NSOpenGLPixelFormat *)format
{
    self = [super initWithFrame:frame pixelFormat:format];
    if (self) {
        _textures = [NSMutableDictionary dictionary];
        _maxTextureSide = 2048;
    }
    return self;
}

- (void)dealloc
{
    [self finishDrawing];
}

- (void)finishDrawing
{
    if (!_ready) {
        return;
    }
    NSOpenGLContext *context = [self openGLContext];
    if ([context view] == self) {
        [context makeCurrentContext];
        for (PLSlideTexture *t in [_textures allValues]) {
            GLuint name = t.name;
            glDeleteTextures(1, &name);
        }
        if (_overlay) {
            GLuint name = _overlay.name;
            glDeleteTextures(1, &name);
        }
    }
    [_textures removeAllObjects];
    _overlay = nil;
    _overlayText = nil;
    _ready = NO;
    // Detached while its window is still there: a context left on a
    // window that is gone draws into nothing and the X server complains
    [self clearGLContext];
}

- (BOOL)acceptsFirstResponder
{
    return YES;
}

- (BOOL)isOpaque
{
    return YES;
}

#pragma mark - Setting up

- (void)prepareOpenGL
{
    [super prepareOpenGL];
    [self setUpGL];
}

- (void)prepareToDraw
{
    NSOpenGLContext *context = [self openGLContext];
    if ([context view] != self) {
        [context setView:self];
    }
    [context makeCurrentContext];
    [self setUpGL];
    [self reshape];
}

- (void)setUpGL
{
    if (_ready) {
        return;
    }
    _ready = YES;
    glGetIntegerv(GL_MAX_TEXTURE_SIZE, &_maxTextureSide);
    if (_maxTextureSide < 64) {
        _maxTextureSide = 1024;
    }
    // Textures of any size came with OpenGL 2.0; before, only with the
    // extension.  Without either they are padded to powers of two.
    const char *version = (const char *)glGetString(GL_VERSION);
    const char *extensions = (const char *)glGetString(GL_EXTENSIONS);
    BOOL anySize = (version && atoi(version) >= 2) || hasExtension(extensions, "GL_ARB_texture_non_power_of_two");
    _powerOfTwoOnly = !anySize;
    askForVerticalSync();
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_LIGHTING);
    glEnable(GL_TEXTURE_2D);
    glEnable(GL_BLEND);
    glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
    glClearColor(0, 0, 0, 1);
}

- (void)reshape
{
    [super reshape];
    if (!_ready) {
        return;
    }
    NSSize pixels = [self pixelSize];
    glViewport(0, 0, (GLsizei)pixels.width, (GLsizei)pixels.height);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    // The screen from 0 to 1 both ways, from the top left, as the windows
    // of the pan and zoom and the rows of the pictures are
    glOrtho(0, 1, 1, 0, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
}

- (NSUInteger)maximumPictureSide
{
    return (NSUInteger)_maxTextureSide;
}

- (NSSize)pixelSize
{
    // Window coordinates are device pixels, even when the window is scaled
    return [self convertRect:[self bounds] toView:nil].size;
}

#pragma mark - Pictures

- (PLSlideTexture *)textureOfBitmap:(PLBitmap *)bitmap
{
    NSUInteger w = bitmap.width;
    NSUInteger h = bitmap.height;
    if (w == 0 || h == 0 || w > (NSUInteger)_maxTextureSide || h > (NSUInteger)_maxTextureSide) {
        return nil;
    }
    NSUInteger tw = _powerOfTwoOnly ? powerOfTwoAtLeast(w) : w;
    NSUInteger th = _powerOfTwoOnly ? powerOfTwoAtLeast(h) : h;
    GLuint name = 0;
    glGenTextures(1, &name);
    glBindTexture(GL_TEXTURE_2D, name);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
    const uint8_t *pixels = [bitmap pixels];
    if (tw == w && th == h) {
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, (GLsizei)w, (GLsizei)h, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    } else {
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, (GLsizei)tw, (GLsizei)th, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, (GLsizei)w, (GLsizei)h, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
        [self repeatEdgesOf:bitmap intoTextureWidth:tw height:th];
    }
    PLSlideTexture *t = [[PLSlideTexture alloc] init];
    t.name = name;
    t.width = w;
    t.height = h;
    t.maxS = (GLfloat)w / (GLfloat)tw;
    t.maxT = (GLfloat)h / (GLfloat)th;
    return t;
}

// A padded texture repeats the picture's last column and row once, so
// filtering at the picture's edge does not blend in the empty padding
- (void)repeatEdgesOf:(PLBitmap *)bitmap intoTextureWidth:(NSUInteger)tw height:(NSUInteger)th
{
    NSUInteger w = bitmap.width;
    NSUInteger h = bitmap.height;
    const uint8_t *pixels = [bitmap pixels];
    if (w < tw) {
        NSMutableData *column = [NSMutableData dataWithLength:h * 4];
        uint8_t *c = [column mutableBytes];
        for (NSUInteger y = 0; y < h; y++) {
            memcpy(c + y * 4, pixels + (y * w + w - 1) * 4, 4);
        }
        glTexSubImage2D(GL_TEXTURE_2D, 0, (GLint)w, 0, 1, (GLsizei)h, GL_RGBA, GL_UNSIGNED_BYTE, c);
    }
    if (h < th) {
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, (GLint)h, (GLsizei)w, 1, GL_RGBA, GL_UNSIGNED_BYTE,
                        pixels + (h - 1) * w * 4);
    }
}

- (void)addPicture:(PLBitmap *)bitmap key:(NSInteger)key
{
    if (!_ready || bitmap == nil) {
        return;
    }
    [[self openGLContext] makeCurrentContext];
    [self removePictureWithKey:key];
    PLSlideTexture *t = [self textureOfBitmap:bitmap];
    if (t) {
        _textures[@(key)] = t;
    }
}

- (void)removePictureWithKey:(NSInteger)key
{
    PLSlideTexture *t = _textures[@(key)];
    if (t == nil) {
        return;
    }
    [[self openGLContext] makeCurrentContext];
    GLuint name = t.name;
    glDeleteTextures(1, &name);
    [_textures removeObjectForKey:@(key)];
}

- (BOOL)hasPictureWithKey:(NSInteger)key
{
    return _textures[@(key)] != nil;
}

- (void)setOverlayText:(NSString *)text
{
    if ((text == nil && _overlayText == nil) || [text isEqual:_overlayText] || !_ready) {
        return;
    }
    _overlayText = [text copy];
    [[self openGLContext] makeCurrentContext];
    if (_overlay) {
        GLuint name = _overlay.name;
        glDeleteTextures(1, &name);
        _overlay = nil;
    }
    PLBitmap *bitmap = text ? overlayBitmap(text) : nil;
    if (bitmap) {
        _overlay = [self textureOfBitmap:bitmap];
    }
}

#pragma mark - Drawing

static void drawQuad(PLSlideTexture *t, double x0, double y0, double x1, double y1)
{
    glBindTexture(GL_TEXTURE_2D, t.name);
    glBegin(GL_QUADS);
    glTexCoord2f(0, 0);
    glVertex2d(x0, y0);
    glTexCoord2f(t.maxS, 0);
    glVertex2d(x1, y0);
    glTexCoord2f(t.maxS, t.maxT);
    glVertex2d(x1, y1);
    glTexCoord2f(0, t.maxT);
    glVertex2d(x0, y1);
    glEnd();
}

- (void)drawLayers:(const PLSlideLayer *)layers count:(NSUInteger)count overlayAlpha:(double)overlayAlpha
{
    _layerCount = MIN(count, sizeof(_layers) / sizeof(_layers[0]));
    if (_layerCount > 0) {
        memcpy(_layers, layers, _layerCount * sizeof(PLSlideLayer));
    }
    _overlayAlpha = overlayAlpha;
    if (!_ready || [self window] == nil) {
        return;
    }
    [[self openGLContext] makeCurrentContext];
    [self drawStoredFrame];
    [[self openGLContext] flushBuffer];
}

- (void)drawStoredFrame
{
    glClear(GL_COLOR_BUFFER_BIT);
    // Added onto black: one photo shows as it is, and in a dissolve the
    // two shares make a whole picture, also where only one has a photo
    glBlendFunc(GL_SRC_ALPHA, GL_ONE);
    for (NSUInteger i = 0; i < _layerCount; i++) {
        PLSlideLayer layer = _layers[i];
        PLSlideTexture *t = _textures[@(layer.picture)];
        PLPanZoomRect r = layer.window;
        if (t == nil || layer.alpha <= 0 || r.width <= 0 || r.height <= 0) {
            continue;
        }
        glColor4d(1, 1, 1, MIN(1, layer.alpha));
        // The whole picture, placed so its window fills the screen; the
        // viewport cuts off the rest
        drawQuad(t, -r.x / r.width, -r.y / r.height, (1 - r.x) / r.width, (1 - r.y) / r.height);
    }
    if (_overlay && _overlayAlpha > 0) {
        NSSize screen = [self pixelSize];
        if (screen.width > 0 && screen.height > 0) {
            glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
            glColor4d(1, 1, 1, MIN(1, _overlayAlpha));
            double w = _overlay.width / screen.width;
            double h = _overlay.height / screen.height;
            double x = floor((screen.width - _overlay.width) / 2) / screen.width;
            double y = (screen.height - kOverlayBottom - _overlay.height) / screen.height;
            drawQuad(_overlay, x, y, x + w, y + h);
        }
    }
}

- (void)drawRect:(NSRect)rect
{
    if (!_ready) {
        return;
    }
    [[self openGLContext] makeCurrentContext];
    [self drawStoredFrame];
    [[self openGLContext] flushBuffer];
}

#pragma mark - Events

- (void)keyDown:(NSEvent *)event
{
    [_slideDelegate slideViewKeyDown:event];
}

- (void)mouseDown:(NSEvent *)event
{
    [_slideDelegate slideViewMouseDown:event];
}

- (void)rightMouseDown:(NSEvent *)event
{
    [_slideDelegate slideViewMouseDown:event];
}

- (void)mouseMoved:(NSEvent *)event
{
    [_slideDelegate slideViewMouseMoved:event];
}

@end
