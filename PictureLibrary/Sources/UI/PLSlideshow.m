/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSlideshow.h"
#import "PLPhoto.h"
#import "PLThumbnailCache.h"
#import "AppearanceMetrics.h"

static NSString *const kChannel = @"slideshow";
/// How long one photo takes to fade into the next, and how often the
/// picture is drawn meanwhile.
static const NSTimeInterval kFadeSeconds = 1.0;
static const NSTimeInterval kFrameSeconds = 1.0 / 30.0;
/// A step made with the keys fades faster.
static const NSTimeInterval kQuickFadeSeconds = 0.3;
static const NSTimeInterval kHintSeconds = 2.5;

@interface PLSlideWindow : NSWindow
@end

@implementation PLSlideWindow

- (BOOL)canBecomeKeyWindow
{
    return YES;
}

// Not main: so the theme puts no menu bar in it
- (BOOL)canBecomeMainWindow
{
    return NO;
}

@end

@interface PLSlideshow ()
- (void)drawInView:(NSView *)view;
- (void)step:(NSInteger)by;
- (void)togglePause;
@end

@interface PLSlideView : NSView
@property (nonatomic, weak) PLSlideshow *show;
@end

@implementation PLSlideView

- (BOOL)isFlipped
{
    return YES;
}

- (BOOL)acceptsFirstResponder
{
    return YES;
}

- (BOOL)isOpaque
{
    return YES;
}

- (void)drawRect:(NSRect)rect
{
    [_show drawInView:self];
}

- (void)keyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
    switch (c) {
    case 27:
    case 'q':
        [_show stop];
        break;
    case NSLeftArrowFunctionKey:
    case NSUpArrowFunctionKey:
        [_show step:-1];
        break;
    case NSRightArrowFunctionKey:
    case NSDownArrowFunctionKey:
    case NSCarriageReturnCharacter:
        [_show step:1];
        break;
    case ' ':
        [_show togglePause];
        break;
    default:
        [super keyDown:event];
        break;
    }
}

- (void)mouseDown:(NSEvent *)event
{
    [_show step:1];
}

- (void)rightMouseDown:(NSEvent *)event
{
    [_show stop];
}

@end

@implementation PLSlideshow {
    NSArray *_photos;
    NSUInteger _index;
    PLThumbnailCache *_thumbnails;
    NSTimeInterval _seconds;
    PLSlideWindow *_window;
    PLSlideView *_view;
    // The photo shown, the one it fades from, and how far the fade is
    NSImage *_current;
    NSImage *_previous;
    NSDate *_fadeStart;
    NSTimeInterval _fadeLength;
    NSTimer *_frameTimer;
    // The next photo, made while the current one is shown
    NSImage *_next;
    NSUInteger _nextIndex;
    BOOL _nextWanted;
    NSTimer *_advanceTimer;
    BOOL _paused;
    BOOL _running;
    NSString *_hint;
    NSDate *_hintUntil;
}

- (instancetype)initWithPhotos:(NSArray *)photos start:(NSUInteger)start
                    thumbnails:(PLThumbnailCache *)thumbnails seconds:(NSTimeInterval)seconds
{
    self = [super init];
    if (self) {
        _photos = [photos copy];
        _index = start < [photos count] ? start : 0;
        _thumbnails = thumbnails;
        _seconds = MAX(1, seconds);
    }
    return self;
}

- (void)dealloc
{
    [_frameTimer invalidate];
    [_advanceTimer invalidate];
}

- (NSUInteger)side
{
    NSRect f = [_window frame];
    return (NSUInteger)MAX(512, MAX(NSWidth(f), NSHeight(f)));
}

- (void)start
{
    if ([_photos count] == 0) {
        return;
    }
    NSRect frame = [[NSScreen mainScreen] frame];
    _window = [[PLSlideWindow alloc] initWithContentRect:frame styleMask:NSBorderlessWindowMask
                                                 backing:NSBackingStoreBuffered defer:NO];
    [_window setReleasedWhenClosed:NO];
    [_window setBackgroundColor:[NSColor blackColor]];
    [_window setLevel:NSScreenSaverWindowLevel];
    _view = [[PLSlideView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(frame), NSHeight(frame))];
    _view.show = self;
    [_window setContentView:_view];
    [_window makeKeyAndOrderFront:nil];
    [_window makeFirstResponder:_view];
    _running = YES;
    // The thumbnail at once, so the screen is not black while the first
    // large picture is made
    _current = [_thumbnails cachedThumbnailForPhoto:_photos[_index]];
    [self say:@"Left and Right go back and on - Space pauses - Escape ends"];
    [self showIndex:_index fade:kQuickFadeSeconds];
}

- (void)stop
{
    if (!_running) {
        return;
    }
    _running = NO;
    [_frameTimer invalidate];
    _frameTimer = nil;
    [_advanceTimer invalidate];
    _advanceTimer = nil;
    [_window orderOut:nil];
    PLPhoto *photo = _index < [_photos count] ? _photos[_index] : nil;
    [_delegate slideshowDidEnd:self atPhoto:photo];
}

#pragma mark - Changing photos

/// Makes the photo at INDEX and fades to it when it is ready.
- (void)showIndex:(NSUInteger)index fade:(NSTimeInterval)fade
{
    _index = index;
    _nextWanted = NO;
    _next = nil;
    __weak PLSlideshow *weakSelf = self;
    [_thumbnails renderPhoto:_photos[index] edits:nil maxSide:[self side] channel:kChannel
                  completion:^(NSImage *image) {
        PLSlideshow *me = weakSelf;
        if (me && me->_running) {
            [me fadeTo:image ?: me->_current length:fade];
            [me prepareNext];
        }
    }];
}

- (void)fadeTo:(NSImage *)image length:(NSTimeInterval)length
{
    _previous = _current;
    _current = image;
    _fadeStart = [NSDate date];
    _fadeLength = length;
    if (_frameTimer == nil) {
        _frameTimer = [NSTimer scheduledTimerWithTimeInterval:kFrameSeconds target:self
                                                     selector:@selector(frame:) userInfo:nil repeats:YES];
    }
    [_view setNeedsDisplay:YES];
    [self restartAdvance];
}

- (void)frame:(NSTimer *)timer
{
    [_view setNeedsDisplay:YES];
    if (_fadeStart == nil || -[_fadeStart timeIntervalSinceNow] >= _fadeLength) {
        _fadeStart = nil;
        _previous = nil;
        BOOL hint = _hint != nil && [_hintUntil timeIntervalSinceNow] > 0;
        if (!hint) {
            [_frameTimer invalidate];
            _frameTimer = nil;
        }
    }
}

/// The next photo is made in the background while this one is shown.
- (void)prepareNext
{
    if ([_photos count] < 2) {
        return;
    }
    NSUInteger nextIndex = (_index + 1) % [_photos count];
    __weak PLSlideshow *weakSelf = self;
    [_thumbnails renderPhoto:_photos[nextIndex] edits:nil maxSide:[self side] channel:kChannel
                  completion:^(NSImage *image) {
        PLSlideshow *me = weakSelf;
        if (me == nil || !me->_running) {
            return;
        }
        me->_next = image;
        me->_nextIndex = nextIndex;
        // Its time came while it was being made
        if (me->_nextWanted) {
            [me advance:nil];
        }
    }];
}

- (void)restartAdvance
{
    [_advanceTimer invalidate];
    _advanceTimer = nil;
    if (_paused || [_photos count] < 2) {
        return;
    }
    _advanceTimer = [NSTimer scheduledTimerWithTimeInterval:_seconds + _fadeLength target:self
                                                   selector:@selector(advance:) userInfo:nil repeats:NO];
}

- (void)advance:(NSTimer *)timer
{
    if (timer) {
        _advanceTimer = nil;
    }
    if (_paused || !_running) {
        return;
    }
    if (_next == nil) {
        _nextWanted = YES;
        return;
    }
    _nextWanted = NO;
    _index = _nextIndex;
    NSImage *image = _next;
    _next = nil;
    [self fadeTo:image length:kFadeSeconds];
    [self prepareNext];
}

- (void)step:(NSInteger)by
{
    NSInteger count = (NSInteger)[_photos count];
    if (count == 0) {
        return;
    }
    if (by > 0 && _next != nil) {
        _index = _nextIndex;
        NSImage *image = _next;
        _next = nil;
        [self fadeTo:image length:kQuickFadeSeconds];
        [self prepareNext];
        return;
    }
    NSUInteger index = (NSUInteger)(((NSInteger)_index + by + count) % count);
    [self showIndex:index fade:kQuickFadeSeconds];
}

- (void)togglePause
{
    _paused = !_paused;
    [self say:_paused ? @"Paused - Space plays on" : @"Playing"];
    if (_paused) {
        [_advanceTimer invalidate];
        _advanceTimer = nil;
    } else {
        [self advance:nil];
        [self restartAdvance];
    }
}

- (void)say:(NSString *)text
{
    _hint = [text copy];
    _hintUntil = [NSDate dateWithTimeIntervalSinceNow:kHintSeconds];
    if (_frameTimer == nil) {
        _frameTimer = [NSTimer scheduledTimerWithTimeInterval:kFrameSeconds target:self
                                                     selector:@selector(frame:) userInfo:nil repeats:YES];
    }
    [_view setNeedsDisplay:YES];
}

#pragma mark - Drawing

static void drawFitted(NSImage *image, NSRect bounds, CGFloat fraction)
{
    NSSize s = [image size];
    if (image == nil || s.width <= 0 || s.height <= 0 || fraction <= 0) {
        return;
    }
    CGFloat z = MIN(NSWidth(bounds) / s.width, NSHeight(bounds) / s.height);
    NSRect r = NSMakeRect(floor(NSMidX(bounds) - s.width * z / 2), floor(NSMidY(bounds) - s.height * z / 2),
                          floor(s.width * z), floor(s.height * z));
    [image drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:fraction
       respectFlipped:YES hints:nil];
}

- (void)drawInView:(NSView *)view
{
    NSRect b = [view bounds];
    [[NSColor blackColor] set];
    NSRectFill(b);
    CGFloat t = 1;
    if (_fadeStart && _fadeLength > 0) {
        t = MIN(1, -[_fadeStart timeIntervalSinceNow] / _fadeLength);
    }
    if (_previous && t < 1) {
        drawFitted(_previous, b, 1 - t);
    }
    drawFitted(_current, b, t);

    if (_hint && [_hintUntil timeIntervalSinceNow] > 0) {
        NSDictionary *attrs = @{NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_13,
                                NSForegroundColorAttributeName: [NSColor whiteColor]};
        NSSize s = [_hint sizeWithAttributes:attrs];
        NSRect h = NSMakeRect(floor(NSMidX(b) - s.width / 2 - 14), NSMaxY(b) - 60, ceil(s.width) + 28,
                              ceil(s.height) + 12);
        [[NSColor colorWithCalibratedWhite:0.1 alpha:0.8] set];
        [[NSBezierPath bezierPathWithRoundedRect:h xRadius:8 yRadius:8] fill];
        [_hint drawAtPoint:NSMakePoint(NSMinX(h) + 14, NSMinY(h) + 6) withAttributes:attrs];
    }
}

@end
