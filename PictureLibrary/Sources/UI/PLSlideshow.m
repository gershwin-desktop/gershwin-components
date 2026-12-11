/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLSlideshow.h"
#import "PLSlideViews.h"
#import "PLSlideshowSettings.h"
#import "PLSlideshowTiming.h"
#import "PLPanZoom.h"
#import "PLPhoto.h"
#import "PLRender.h"
#import "PLThumbnailCache.h"
#import "PLSoundtrackPlayer.h"
#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <time.h>

/// Each frame is worked out from the time, not counted, so a late frame
/// shows the photos where they should be by then.
static const NSTimeInterval kFrameSeconds = 1.0 / 60.0;
/// A step made with the keys does not wait for the usual transition.
static const NSTimeInterval kQuickTransitionSeconds = 0.5;
/// The show ends by fading to black, at least this long.
static const NSTimeInterval kEndFadeSeconds = 1.0;
/// The music fades out this long when the show ends.
static const NSTimeInterval kMusicFadeSeconds = 2.0;
/// How long the help line stays after the mouse moved, and how long it
/// then takes to fade.
static const NSTimeInterval kOverlaySeconds = 3.0;
static const NSTimeInterval kOverlayFadeSeconds = 0.6;
/// Pictures larger than this are not made, whatever the screen.
static const NSUInteger kLargestSide = 4096;

static NSString *const kHelpText = @"Left and Right go back and on   -   Space pauses   -   Escape or a click ends";
static NSString *const kPausedText = @"Paused   -   Space plays on   -   Left and Right go back and on   -   Escape ends";

static double monotonicSeconds(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

#pragma mark - Window manager

static BOOL XWindowOf(NSWindow *window, Display **display, Window *xid)
{
    GSDisplayServer *server = GSServerForWindow(window);
    *display = (Display *)[server serverDevice];
    *xid = (Window)(uintptr_t)[server windowDevice:[window windowNumber]];
    return *display != NULL && *xid != 0;
}

// Whether the window manager offers full screen (_NET_SUPPORTED); without
// one the window is simply as big as the screen
static BOOL WindowManagerDoesFullScreen(NSWindow *window)
{
    Display *display = NULL;
    Window xid = 0;
    if (!XWindowOf(window, &display, &xid)) {
        return NO;
    }
    Atom supported = XInternAtom(display, "_NET_SUPPORTED", False);
    Atom fullScreen = XInternAtom(display, "_NET_WM_STATE_FULLSCREEN", False);
    Atom type = None;
    int format = 0;
    unsigned long count = 0;
    unsigned long remaining = 0;
    unsigned char *data = NULL;
    BOOL found = NO;
    if (XGetWindowProperty(display, DefaultRootWindow(display), supported, 0, 65536, False, XA_ATOM, &type,
                           &format, &count, &remaining, &data) == Success && data) {
        const Atom *atoms = (const Atom *)data;
        for (unsigned long i = 0; i < count && !found; i++) {
            found = atoms[i] == fullScreen;
        }
        XFree(data);
    }
    return found;
}

// Asks the window manager to show the window above everything, panels
// and menu bar included (EWMH)
static void AskForFullScreen(NSWindow *window)
{
    Display *display = NULL;
    Window xid = 0;
    if (!XWindowOf(window, &display, &xid)) {
        return;
    }
    XEvent event;
    memset(&event, 0, sizeof(event));
    event.xclient.type = ClientMessage;
    event.xclient.window = xid;
    event.xclient.message_type = XInternAtom(display, "_NET_WM_STATE", False);
    event.xclient.format = 32;
    event.xclient.data.l[0] = 1;   // add
    event.xclient.data.l[1] = (long)XInternAtom(display, "_NET_WM_STATE_FULLSCREEN", False);
    event.xclient.data.l[3] = 1;   // the request comes from an application
    XSendEvent(display, DefaultRootWindow(display), False, SubstructureRedirectMask | SubstructureNotifyMask,
               &event);
    XFlush(display);
}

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

/// A photo on its way across the screen: from when, for how long, and
/// along which path.
@interface PLSlide : NSObject
@property (nonatomic, assign) NSUInteger position;
@property (nonatomic, assign) NSUInteger photoIndex;
@property (nonatomic, assign) PLPanZoomPath path;
@property (nonatomic, assign) double start;
@property (nonatomic, assign) double duration;
@end

@implementation PLSlide
@end

@interface PLSlideshow () <PLSlideViewDelegate>
@end

@implementation PLSlideshow {
    NSArray *_photos;
    NSUInteger _startIndex;
    PLThumbnailCache *_thumbnails;
    PLSlideshowSettings *_settings;
    PLSoundtrackPlayer *_soundtrack;
    PLSlideWindow *_window;
    NSView<PLSlideRendering> *_view;
    NSTimer *_timer;
    BOOL _running;

    // Positions in _order, which holds indexes of _photos
    NSArray *_order;
    NSUInteger _position;
    double _slotSeconds;
    double _strength;
    NSSize _screen;

    // The pictures made (photo index -> size in pixels), those asked for,
    // and those that could not be made
    NSMutableDictionary *_pictureSizes;
    NSMutableSet *_requested;
    NSMutableSet *_failed;

    PLSlide *_current;
    PLSlide *_outgoing;
    BOOL _transitioning;
    double _transitionStart;
    double _transitionLength;
    PLSlideTransition _transitionKind;
    BOOL _ending;
    // A step asked for whose photo is still being made
    NSUInteger _pendingStep;

    // The show's clock stands still while it is paused
    double _clockOrigin;
    double _pausedAt;
    double _pausedTotal;
    BOOL _paused;

    double _overlayUntil;
    BOOL _cursorHidden;
}

- (instancetype)initWithPhotos:(NSArray *)photos start:(NSUInteger)start
                    thumbnails:(PLThumbnailCache *)thumbnails settings:(PLSlideshowSettings *)settings
                    soundtrack:(PLSoundtrackPlayer *)soundtrack
{
    self = [super init];
    if (self) {
        _soundtrack = soundtrack;
        _photos = [photos copy];
        _startIndex = start < [photos count] ? start : 0;
        _thumbnails = thumbnails;
        _settings = [settings copy] ?: [[PLSlideshowSettings alloc] init];
        _pictureSizes = [NSMutableDictionary dictionary];
        _requested = [NSMutableSet set];
        _failed = [NSMutableSet set];
        _pendingStep = NSNotFound;
    }
    return self;
}

- (void)dealloc
{
    [_timer invalidate];
}

#pragma mark - Starting and ending

- (void)start
{
    if ([_photos count] == 0 || _running) {
        return;
    }
    NSRect frame = [[NSScreen mainScreen] frame];
    _window = [[PLSlideWindow alloc] initWithContentRect:frame styleMask:NSBorderlessWindowMask
                                                 backing:NSBackingStoreBuffered defer:NO];
    [_window setReleasedWhenClosed:NO];
    [_window setBackgroundColor:[NSColor blackColor]];
    [_window setLevel:NSScreenSaverWindowLevel];
    [_window setAcceptsMouseMovedEvents:YES];
    NSRect bounds = NSMakeRect(0, 0, NSWidth(frame), NSHeight(frame));
    _view = [PLSlideGLView viewWithFrame:bounds];
    if (_view == nil) {
        NSLog(@"PictureLibrary: no OpenGL, the slideshow is drawn without it");
        _view = [[PLSlideImageView alloc] initWithFrame:bounds];
    }
    [_view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    _view.slideDelegate = self;
    [_window setContentView:_view];
    [_window makeKeyAndOrderFront:nil];
    [_window makeFirstResponder:_view];
    if (WindowManagerDoesFullScreen(_window)) {
        AskForFullScreen(_window);
    }
    [_view prepareToDraw];
    _screen = [_view pixelSize];
    if (_screen.width < 1 || _screen.height < 1) {
        _screen = frame.size;
    }

    _running = YES;
    uint64_t seed = (uint64_t)(monotonicSeconds() * 1000);
    _order = PLSlideshowOrder([_photos count], _startIndex, _settings.shuffle, seed);
    _position = 0;
    _slotSeconds = MAX(_settings.transitionSeconds + 0.5, _settings.secondsPerPhoto);
    if (_settings.fitToMusic && _soundtrack.length > 0) {
        _slotSeconds = PLSlideSecondsToFit([_order count], _soundtrack.length, _settings.transitionSeconds,
                                           PLSlideFitMinimumSeconds, PLSlideFitMaximumSeconds, _slotSeconds);
    }
    _strength = _settings.panAndZoom ? PLPanZoomStrength(_settings.panZoomAmount) : 0;
    _clockOrigin = monotonicSeconds();
    [self showOverlay];
    [self updatePictures];
    [self drawFrame];
    [_soundtrack start];
    _timer = [NSTimer timerWithTimeInterval:kFrameSeconds target:self selector:@selector(tick:) userInfo:nil
                                    repeats:YES];
    // Also while a menu or a modal panel runs, so the show never stalls
    for (NSString *mode in @[NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode]) {
        [[NSRunLoop currentRunLoop] addTimer:_timer forMode:mode];
    }
}

- (void)stop
{
    if (!_running) {
        return;
    }
    _running = NO;
    [_timer invalidate];
    _timer = nil;
    [self setCursorHidden:NO];
    [_soundtrack fadeOutAndStopAfter:kMusicFadeSeconds];
    _soundtrack = nil;
    [_view finishDrawing];
    [_window orderOut:nil];
    PLPhoto *photo = nil;
    PLSlide *shown = _current ?: _outgoing;
    if (shown) {
        photo = _photos[shown.photoIndex];
    } else if (_position < [_order count]) {
        photo = _photos[[_order[_position] unsignedIntegerValue]];
    }
    [_delegate slideshowDidEnd:self atPhoto:photo];
}

#pragma mark - Time

- (double)now
{
    double clock = _paused ? _pausedAt : monotonicSeconds();
    return clock - _clockOrigin - _pausedTotal;
}

- (void)togglePause
{
    if (_ending) {
        return;
    }
    if (_paused) {
        _pausedTotal += monotonicSeconds() - _pausedAt;
        _paused = NO;
        [_soundtrack resume];
    } else {
        _pausedAt = monotonicSeconds();
        _paused = YES;
        [_soundtrack pause];
    }
    [self showOverlay];
}

#pragma mark - Pictures

- (NSUInteger)photoAtPosition:(NSUInteger)position
{
    return [_order[position % [_order count]] unsignedIntegerValue];
}

- (uint64_t)seedOfPhoto:(NSUInteger)photoIndex
{
    PLPhoto *photo = _photos[photoIndex];
    return (uint64_t)photo.photoID * 0x9E3779B97F4A7C15ULL + (uint64_t)photoIndex;
}

- (PLPanZoomPath)pathForPhoto:(NSUInteger)photoIndex size:(NSSize)size
{
    double screenAspect = _screen.width / _screen.height;
    double aspect = size.height > 0 ? size.width / size.height : screenAspect;
    return PLPanZoomPathMake(aspect, screenAspect, [self seedOfPhoto:photoIndex], _strength);
}

/// The positions whose pictures are wanted now, the most urgent first:
/// the one shown, the next two, the one before.
- (NSArray *)wantedPositions
{
    NSUInteger count = [_order count];
    NSMutableArray *wanted = [NSMutableArray array];
    void (^want)(NSUInteger) = ^(NSUInteger position) {
        NSNumber *p = @(position % count);
        if (![wanted containsObject:p]) {
            [wanted addObject:p];
        }
    };
    if (_pendingStep != NSNotFound) {
        want(_pendingStep);
    }
    want(_position);
    want(_position + 1);
    want(_position + 2);
    want(_position + count - 1);
    return wanted;
}

/// Asks for the pictures soon needed and lets go of the others, so only
/// a few textures are kept and none is made twice while it is kept.
- (void)updatePictures
{
    NSMutableSet *keep = [NSMutableSet set];
    for (NSNumber *position in [self wantedPositions]) {
        [keep addObject:@([self photoAtPosition:[position unsignedIntegerValue]])];
    }
    if (_current) {
        [keep addObject:@(_current.photoIndex)];
    }
    if (_outgoing) {
        [keep addObject:@(_outgoing.photoIndex)];
    }
    for (NSNumber *photoIndex in [_pictureSizes allKeys]) {
        if (![keep containsObject:photoIndex]) {
            [_view removePictureWithKey:[photoIndex integerValue]];
            [_pictureSizes removeObjectForKey:photoIndex];
        }
    }
    for (NSNumber *position in [self wantedPositions]) {
        [self requestPhoto:[self photoAtPosition:[position unsignedIntegerValue]]];
    }
}

- (void)requestPhoto:(NSUInteger)photoIndex
{
    NSNumber *key = @(photoIndex);
    if (_pictureSizes[key] || [_requested containsObject:key] || [_failed containsObject:key]) {
        return;
    }
    [_requested addObject:key];
    PLPhoto *photo = _photos[photoIndex];
    // Big enough for the closest view of its pan and zoom, no bigger
    NSSize edited = [photo editedSize];
    PLPanZoomPath path = [self pathForPhoto:photoIndex size:edited];
    double needed = PLPanZoomPixelsNeeded(edited.width, edited.height, _screen.width, _screen.height, path);
    NSUInteger side = (NSUInteger)MIN(MIN(needed, (double)[_view maximumPictureSide]), (double)kLargestSide);
    side = MAX(side, 64);
    NSString *channel = [NSString stringWithFormat:@"slideshow-%lld", (long long)photo.photoID];
    __weak PLSlideshow *weakSelf = self;
    [_thumbnails renderBitmapOfPhoto:photo edits:nil maxSide:side channel:channel completion:^(PLBitmap *bitmap) {
        [weakSelf receiveBitmap:bitmap forPhoto:photoIndex];
    }];
}

- (void)receiveBitmap:(PLBitmap *)bitmap forPhoto:(NSUInteger)photoIndex
{
    NSNumber *key = @(photoIndex);
    [_requested removeObject:key];
    if (!_running) {
        return;
    }
    if (bitmap == nil) {
        [_failed addObject:key];
        return;
    }
    // Uploaded once, now, while the photo before it is still shown
    [_view addPicture:bitmap key:(NSInteger)photoIndex];
    if ([_view hasPictureWithKey:(NSInteger)photoIndex]) {
        _pictureSizes[key] = [NSValue valueWithSize:NSMakeSize(bitmap.width, bitmap.height)];
    } else {
        [_failed addObject:key];
    }
}

- (BOOL)isReady:(NSUInteger)position
{
    return _pictureSizes[@([self photoAtPosition:position])] != nil;
}

- (BOOL)hasFailed:(NSUInteger)position
{
    return [_failed containsObject:@([self photoAtPosition:position])];
}

#pragma mark - The show

- (PLSlide *)slideAt:(NSUInteger)position start:(double)start
{
    PLSlide *slide = [[PLSlide alloc] init];
    slide.position = position;
    slide.photoIndex = [self photoAtPosition:position];
    slide.path = [self pathForPhoto:slide.photoIndex size:[_pictureSizes[@(slide.photoIndex)] sizeValue]];
    slide.start = start;
    // It moves through its own slot and on through the dissolve after it
    slide.duration = _slotSeconds + _settings.transitionSeconds;
    return slide;
}

- (void)transitionTo:(NSUInteger)position kind:(PLSlideTransition)kind length:(double)length
{
    double now = [self now];
    _outgoing = _current;
    _current = [self slideAt:position start:now];
    _position = position;
    _transitioning = YES;
    _transitionStart = now;
    _transitionLength = length;
    _transitionKind = kind;
    [self updatePictures];
}

- (void)beginEnding
{
    _ending = YES;
    // The music fades with the last photo
    [_soundtrack fadeOutAndStopAfter:kMusicFadeSeconds];
    _soundtrack = nil;
    _outgoing = _current;
    _current = nil;
    _transitioning = YES;
    _transitionStart = [self now];
    _transitionLength = MAX(kEndFadeSeconds, _settings.transitionSeconds);
    _transitionKind = PLSlideTransitionDissolve;
}

/// The position after POSITION that can be shown, skipping photos that
/// could not be made; NSNotFound at the end of a show that does not
/// repeat.
- (NSUInteger)positionAfter:(NSUInteger)position wrap:(BOOL)wrap
{
    NSUInteger count = [_order count];
    for (NSUInteger i = 1; i <= count; i++) {
        NSUInteger next = position + i;
        if (next >= count && !wrap) {
            return NSNotFound;
        }
        next %= count;
        if (![self hasFailed:next]) {
            return next;
        }
    }
    return NSNotFound;
}

- (void)tick:(NSTimer *)timer
{
    if (!_running) {
        return;
    }
    double now = [self now];
    if (_current == nil && !_ending) {
        [self startFirstSlide];
    } else if (_pendingStep != NSNotFound) {
        if ([self isReady:_pendingStep]) {
            NSUInteger step = _pendingStep;
            _pendingStep = NSNotFound;
            [self transitionTo:step kind:PLSlideTransitionDissolve length:_paused ? 0 : kQuickTransitionSeconds];
        } else if ([self hasFailed:_pendingStep]) {
            _pendingStep = NSNotFound;
        }
    }
    if (_transitioning && now >= _transitionStart + _transitionLength) {
        _transitioning = NO;
        _outgoing = nil;
        if (_ending) {
            [self stop];
            return;
        }
        [self updatePictures];
    }
    if (_current && !_transitioning && !_ending && _pendingStep == NSNotFound
        && now >= _current.start + _slotSeconds) {
        [self advance];
    }
    [self drawFrame];
}

- (void)startFirstSlide
{
    if ([self hasFailed:_position]) {
        NSUInteger next = [self positionAfter:_position wrap:NO];
        if (next == NSNotFound) {
            [self stop];
            return;
        }
        _position = next;
        [self updatePictures];
    }
    if ([self isReady:_position]) {
        // Out of black, as long as any other transition
        [self transitionTo:_position kind:PLSlideTransitionDissolve length:_settings.transitionSeconds];
    }
}

- (void)advance
{
    NSUInteger next = [self positionAfter:_position wrap:_settings.repeat];
    if (next == NSNotFound) {
        [self beginEnding];
        return;
    }
    // A photo not made yet is waited for; the one shown keeps drifting
    if ([self isReady:next]) {
        [self transitionTo:next kind:_settings.transition length:_settings.transitionSeconds];
    }
}

- (void)step:(NSInteger)by
{
    if (_ending || [_order count] == 0) {
        return;
    }
    NSUInteger count = [_order count];
    NSUInteger from = _pendingStep != NSNotFound ? _pendingStep : _position;
    NSUInteger target = (NSUInteger)(((NSInteger)from + by % (NSInteger)count + (NSInteger)count) % (NSInteger)count);
    if (target == _position && _pendingStep == NSNotFound) {
        return;
    }
    _pendingStep = target;
    [self updatePictures];
    // Shown at the next frame if it is ready, else as soon as it is
}

#pragma mark - Drawing

- (PLSlideLayer)layerOf:(PLSlide *)slide at:(double)now alpha:(double)alpha
{
    PLSlideLayer layer;
    layer.picture = (NSInteger)slide.photoIndex;
    double progress = slide.duration > 0 ? (now - slide.start) / slide.duration : 0;
    layer.window = PLPanZoomPathAt(slide.path, progress);
    layer.alpha = alpha;
    return layer;
}

- (void)drawFrame
{
    double now = [self now];
    PLSlideLayer layers[2];
    NSUInteger count = 0;
    double outgoing = 0;
    double incoming = 1;
    if (_transitioning) {
        double progress = _transitionLength > 0 ? (now - _transitionStart) / _transitionLength : 1;
        PLSlideTransitionAlphas(_transitionKind, progress, &outgoing, &incoming);
    }
    if (_outgoing && _transitioning && outgoing > 0) {
        layers[count++] = [self layerOf:_outgoing at:now alpha:outgoing];
    }
    if (_current && incoming > 0) {
        layers[count++] = [self layerOf:_current at:now alpha:incoming];
    }
    [_view drawLayers:layers count:count overlayAlpha:[self overlayAlpha]];
}

#pragma mark - The help line and the pointer

- (void)showOverlay
{
    [_view setOverlayText:_paused ? kPausedText : kHelpText];
    _overlayUntil = monotonicSeconds() + kOverlaySeconds;
    [self setCursorHidden:NO];
}

- (double)overlayAlpha
{
    if (_paused) {
        return 1;
    }
    double left = _overlayUntil - monotonicSeconds();
    if (left <= 0) {
        // Out of the way with the help line, until the mouse moves again
        [self setCursorHidden:YES];
        return 0;
    }
    return MIN(1, left / kOverlayFadeSeconds);
}

- (void)setCursorHidden:(BOOL)hidden
{
    if (hidden == _cursorHidden) {
        return;
    }
    _cursorHidden = hidden;
    if (hidden) {
        [NSCursor hide];
    } else {
        [NSCursor unhide];
    }
}

#pragma mark - PLSlideViewDelegate

- (void)slideViewKeyDown:(NSEvent *)event
{
    NSString *chars = [event charactersIgnoringModifiers];
    unichar c = [chars length] > 0 ? [chars characterAtIndex:0] : 0;
    switch (c) {
    case 27:
    case 'q':
        [self stop];
        break;
    case NSLeftArrowFunctionKey:
    case NSUpArrowFunctionKey:
        [self step:-1];
        break;
    case NSRightArrowFunctionKey:
    case NSDownArrowFunctionKey:
    case NSCarriageReturnCharacter:
        [self step:1];
        break;
    case ' ':
        [self togglePause];
        break;
    default:
        break;
    }
}

- (void)slideViewMouseDown:(NSEvent *)event
{
    [self stop];
}

- (void)slideViewMouseMoved:(NSEvent *)event
{
    [self showOverlay];
}

@end
