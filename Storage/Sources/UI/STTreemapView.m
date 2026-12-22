/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STTreemapView.h"
#import "STAppearance.h"

@implementation STTreemapView {
    st_tiles _tiles;
    NSBitmapImageRep *_picture;
    NSSize _laidOutSize;
    BOOL _dirty;
    long _hover;
    NSTrackingRectTag _tracking;
}

- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        _selectedTop = ST_NONE;
        _hover = -1;
        _dirty = YES;
    }
    return self;
}

- (void)dealloc
{
    st_tiles_free(&_tiles);
}

- (void)setModel:(STScanModel *)model
{
    _model = model;
    [self reload];
}

- (void)setFolder:(uint32_t)folder
{
    _folder = folder;
    _selectedTop = ST_NONE;
    [self reload];
}

- (void)setSelectedTop:(uint32_t)top
{
    _selectedTop = top;
    [self setNeedsDisplay:YES];
}

- (void)reload
{
    _dirty = YES;
    _hover = -1;
    [self setNeedsDisplay:YES];
}

/* A click selects at once, also while the window is not yet the key
 * window, as list rows do. */
- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    return YES;
}

- (BOOL)isOpaque
{
    return YES;
}

- (void)resetTracking
{
    if (_tracking) {
        [self removeTrackingRect:_tracking];
    }
    _tracking = [self addTrackingRect:[self bounds] owner:self userData:NULL assumeInside:NO];
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    [[self window] setAcceptsMouseMovedEvents:YES];
    [self resetTracking];
}

- (void)setFrameSize:(NSSize)size
{
    [super setFrameSize:size];
    [self resetTracking];
}

/* The tiles are laid out with y running down, as the pixels are. */
- (NSRect)viewRectOfTile:(const st_tile *)t
{
    CGFloat h = NSHeight([self bounds]);
    return NSMakeRect(t->rect.x, h - t->rect.y - t->rect.h, t->rect.w, t->rect.h);
}

- (void)layOut
{
    NSSize size = [self bounds].size;
    int width = (int)size.width, height = (int)size.height;
    _laidOutSize = size;
    _dirty = NO;
    _picture = nil;
    _tiles.count = 0;
    if (_model == nil || width <= 0 || height <= 0) {
        return;
    }
    st_rect bounds = { 0, 0, width, height };
    if (![_model buildTiles:&_tiles folder:_folder bounds:bounds minArea:ST_TREEMAP_MIN_AREA]) {
        _tiles.count = 0;
        return;
    }
    _picture = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                       pixelsWide:width
                                                       pixelsHigh:height
                                                    bitsPerSample:8
                                                  samplesPerPixel:4
                                                         hasAlpha:YES
                                                         isPlanar:NO
                                                   colorSpaceName:NSDeviceRGBColorSpace
                                                      bytesPerRow:width * 4
                                                     bitsPerPixel:32];
    double colors[ST_KIND_COUNT][3];
    int k;
    for (k = 0; k < ST_KIND_COUNT; k++) {
        STKindRGB((st_kind)k, colors[k]);
    }
    st_treemap_render(&_tiles, [_picture bitmapData], width, height, (size_t)width * 4,
                      (const double (*)[3])colors);
}

- (void)drawRect:(NSRect)dirtyRect
{
    if (_dirty || !NSEqualSizes(_laidOutSize, [self bounds].size)) {
        [self layOut];
    }
    [STSidebarColor() set];
    NSRectFill([self bounds]);
    if (_picture != nil) {
        [_picture drawInRect:[self bounds]];
    }
    /* the selected item: a white outline with a thin dark edge */
    if (_selectedTop != ST_NONE) {
        size_t i;
        for (i = 0; i < _tiles.count; i++) {
            if (_tiles.tiles[i].node == _selectedTop) {
                NSRect r = NSInsetRect([self viewRectOfTile:&_tiles.tiles[i]], 1, 1);
                [[NSColor whiteColor] set];
                NSFrameRectWithWidth(r, 2);
                [[NSColor colorWithCalibratedWhite:0.0 alpha:0.5] set];
                NSFrameRectWithWidth(NSInsetRect(r, -1, -1), 1);
                break;
            }
        }
    }
    if (_hover >= 0 && (size_t)_hover < _tiles.count) {
        [[NSColor colorWithCalibratedWhite:1.0 alpha:0.9] set];
        NSFrameRectWithWidth([self viewRectOfTile:&_tiles.tiles[_hover]], 1);
    }
}

- (long)tileAt:(NSEvent *)event
{
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    return st_tiles_hit(&_tiles, p.x, NSHeight([self bounds]) - p.y);
}

- (void)mouseMoved:(NSEvent *)event
{
    long hit = [self tileAt:event];
    if (hit == _hover) {
        return;
    }
    _hover = hit;
    [self setNeedsDisplay:YES];
    if (hit >= 0 && _tiles.tiles[hit].count > 0) {
        const st_tile *t = &_tiles.tiles[hit];
        [_delegate treemapView:self hoversOverSmallItems:t->count size:t->bytes inFolder:t->node];
        return;
    }
    STItem *item = hit >= 0 ? [_model itemForNode:_tiles.tiles[hit].node] : nil;
    [_delegate treemapView:self hoversOver:item];
}

- (void)mouseExited:(NSEvent *)event
{
    _hover = -1;
    [self setNeedsDisplay:YES];
    [_delegate treemapView:self hoversOver:nil];
}

- (void)mouseDown:(NSEvent *)event
{
    long hit = [self tileAt:event];
    if (hit < 0) {
        return;
    }
    uint32_t top = _tiles.tiles[hit].top;
    /* the small items of the shown folder itself belong to no one item */
    if (top == ST_NONE) {
        return;
    }
    if ([event clickCount] >= 2) {
        [_delegate treemapView:self opensTop:top];
    } else {
        [_delegate treemapView:self selectsTop:top];
    }
}

@end
