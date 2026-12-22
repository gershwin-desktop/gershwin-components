/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PlayerViews.h"
#import "AppearanceMetrics.h"
#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xlib.h>
#include <X11/Xatom.h>

// EWMH _NET_WM_STATE actions
enum { NetWMStateRemove = 0, NetWMStateAdd = 1 };

static void PlayerXWindowOf(NSWindow *window, Display **display, Window *xid)
{
    GSDisplayServer *server = GSServerForWindow(window);
    *display = (Display *)[server serverDevice];
    *xid = (Window)(uintptr_t)[server windowDevice:[window windowNumber]];
    if (!*display || !*xid) {
        [NSException raise:NSInternalInconsistencyException
                    format:@"no X11 window for %@", window];
    }
}

// Whether the window manager lists the atom in _NET_SUPPORTED
static BOOL windowManagerSupports(Display *display, Atom atom)
{
    Atom supported = XInternAtom(display, "_NET_SUPPORTED", False);
    Atom type = None;
    int format = 0;
    unsigned long count = 0, remaining = 0;
    unsigned char *data = NULL;
    BOOL found = NO;

    if (XGetWindowProperty(display, DefaultRootWindow(display), supported, 0, 65536,
                           False, XA_ATOM, &type, &format, &count, &remaining,
                           &data) == Success && data) {
        const Atom *atoms = (const Atom *)data;
        for (unsigned long i = 0; i < count && !found; i++) {
            found = (atoms[i] == atom);
        }
        XFree(data);
    }
    return found;
}

void PlayerSetWindowFullScreen(NSWindow *window, BOOL fullScreen)
{
    Display *display = NULL;
    Window xid = 0;
    PlayerXWindowOf(window, &display, &xid);

    XEvent event;
    memset(&event, 0, sizeof(event));
    event.xclient.type = ClientMessage;
    event.xclient.window = xid;
    event.xclient.message_type = XInternAtom(display, "_NET_WM_STATE", False);
    event.xclient.format = 32;
    event.xclient.data.l[0] = fullScreen ? NetWMStateAdd : NetWMStateRemove;
    event.xclient.data.l[1] = XInternAtom(display, "_NET_WM_STATE_FULLSCREEN", False);
    event.xclient.data.l[2] = 0;
    event.xclient.data.l[3] = 1;   // source: an application
    XSendEvent(display, DefaultRootWindow(display), False,
               SubstructureRedirectMask | SubstructureNotifyMask, &event);
    XFlush(display);
}

static int32_t fixed(double v)
{
    return (int32_t)lround(v * 65536.0);
}

NSData *PlayerBottomCurveShapePath(CGFloat depth, CGFloat radius)
{
    // Points: fraction of the width, pixels, fraction of the height, pixels.
    // The bottom is a parabola between the rounded corners (a cubic with its
    // control points a third in from each end), deepest in the middle, where
    // it touches the bottom.  Each corner is a quarter circle as a cubic.
    const double k = 0.5522847498;   // control distance of a quarter circle
    double d = depth;
    double r = radius;
    int32_t v[] = {
        1,
        0, 0, 0, 0, 0,
        1, fixed(1), 0, 0, 0,
        1, fixed(1), 0, fixed(1), fixed(-(d + r)),
        2, fixed(1), 0, fixed(1), fixed(-(d + r) + k * r),
           fixed(1), fixed(-r + k * r), fixed(1), fixed(-d),
           fixed(1), fixed(-r), fixed(1), fixed(-d),
        2, fixed(2.0 / 3), fixed(-r / 3), fixed(1), fixed(d / 3),
           fixed(1.0 / 3), fixed(r / 3), fixed(1), fixed(d / 3),
           0, fixed(r), fixed(1), fixed(-d),
        2, 0, fixed(r - k * r), fixed(1), fixed(-d),
           0, 0, fixed(1), fixed(-(d + r) + k * r),
           0, 0, fixed(1), fixed(-(d + r)),
        3
    };
    return [NSData dataWithBytes:v length:sizeof(v)];
}




void PlayerSetWindowShapePath(NSWindow *window, NSData *path)
{
    Display *display = NULL;
    Window xid = 0;
    PlayerXWindowOf(window, &display, &xid);
    Atom pathAtom = XInternAtom(display, "_WM_SHAPE_PATH", False);

    if (path && windowManagerSupports(display, pathAtom)) {
        NSUInteger count = [path length] / sizeof(int32_t);
        const int32_t *values = [path bytes];
        // Xlib takes 32-bit property items as longs
        long items[count];
        for (NSUInteger i = 0; i < count; i++) {
            items[i] = values[i];
        }
        XChangeProperty(display, xid, pathAtom, XA_INTEGER, 32, PropModeReplace,
                        (unsigned char *)items, (int)count);
    } else {
        XDeleteProperty(display, xid, pathAtom);
    }
    XFlush(display);
}

@implementation PlayerWindow

- (void)setBottomCurveDepth:(CGFloat)depth cornerRadius:(CGFloat)radius
{
    if (depth == _bottomCurveDepth && radius == _bottomCornerRadius) {
        return;
    }
    _bottomCurveDepth = depth;
    _bottomCornerRadius = depth > 0 ? radius : 0;

    NSData *path = nil;
    if (depth > 0) {
        // The outline is in device pixels
        NSRect points = [[self contentView] bounds];
        NSRect pixels = [[self contentView] convertRect:points toView:nil];
        CGFloat scale = NSWidth(points) > 0 ? NSWidth(pixels) / NSWidth(points) : 1.0;
        path = PlayerBottomCurveShapePath(round(depth * scale),
                                          round(_bottomCornerRadius * scale));
    }
    PlayerSetWindowShapePath(self, path);
}

// The frame is saved whole, toolbar included. The stock string leaves out
// the height of a toolbar that is shown, which suits a window whose toolbar
// grows it; here a screen's toolbar comes and goes inside the same frame,
// and the frame is restored before any toolbar is there, so a window closed
// on the radio screen came back that much lower at every start. Same format
// as the stock string: the frame, then the screen's visible frame.
- (NSString *)stringWithSavedFrame
{
    NSRect frame = [self frame];
    NSRect screen = [[self screen] visibleFrame];
    return [NSString stringWithFormat:@"%d %d %d %d %d %d %d %d ",
            (int)NSMinX(frame), (int)NSMinY(frame), (int)NSWidth(frame), (int)NSHeight(frame),
            (int)NSMinX(screen), (int)NSMinY(screen), (int)NSWidth(screen), (int)NSHeight(screen)];
}

@end

@implementation PlayerContentView

- (instancetype)initWithFrame:(NSRect)frame
                   controller:(id<PlayerContentViewController>)controller
{
    self = [super initWithFrame:frame];
    if (self) {
        _controller = controller;
        [self registerForDraggedTypes:@[NSFilenamesPboardType]];
    }
    return self;
}

// Holds the keyboard focus when no text field has it, so Space and the
// arrow keys reach the player.
- (BOOL)acceptsFirstResponder
{
    return YES;
}

- (void)keyDown:(NSEvent *)event
{
    if (![_controller handleKeyDown:event]) {
        [super keyDown:event];
    }
}

- (void)mouseDown:(NSEvent *)event
{
    [[self window] makeFirstResponder:self];
}

- (void)setBlackBackground:(BOOL)black
{
    if (black != _blackBackground) {
        _blackBackground = black;
        [self setNeedsDisplay:YES];
    }
}

- (void)drawRect:(NSRect)rect
{
    // Opaque, so hidden views leave no stale pixels behind; black in full
    // screen, where the picture is all there is to see
    [(_blackBackground ? [NSColor blackColor] : [NSColor windowBackgroundColor]) set];
    NSRectFill(rect);
}

- (BOOL)isOpaque
{
    return YES;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
    if ([[[sender draggingPasteboard] types] containsObject:NSFilenamesPboardType]) {
        [_controller contentViewDragEntered:YES];
        return NSDragOperationCopy;
    }
    return NSDragOperationNone;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender
{
    [_controller contentViewDragEntered:NO];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
    [_controller contentViewDragEntered:NO];
    NSArray *files = [[sender draggingPasteboard] propertyListForType:NSFilenamesPboardType];
    if ([files count] == 0) {
        return NO;
    }
    [_controller handleDroppedFiles:files];
    return YES;
}

@end

@implementation VideoRenderView

- (void)dealloc
{
    [_rep release];
    [super dealloc];
}

- (BOOL)isOpaque
{
    return YES;
}

- (void)setFrameData:(NSData *)data width:(int)width height:(int)height
{
    NSInteger bytesPerRow = (NSInteger)width * 4;
    if (width <= 0 || height <= 0 || (NSInteger)[data length] < bytesPerRow * height) {
        return;
    }

    if (!_rep || [_rep pixelsWide] != width || [_rep pixelsHigh] != height) {
        [self clear];
        _rep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL
                          pixelsWide:width
                          pixelsHigh:height
                       bitsPerSample:8
                     samplesPerPixel:4
                            hasAlpha:YES
                            isPlanar:NO
                      colorSpaceName:NSDeviceRGBColorSpace
                         bytesPerRow:bytesPerRow
                        bitsPerPixel:32];
    }
    memcpy([_rep bitmapData], [data bytes], bytesPerRow * height);
    // Frames arrive from the decoding thread, not from an event; draw now,
    // as damage would otherwise wait for the next X event
    [self setNeedsDisplay:YES];
    [[self window] displayIfNeeded];
}

- (void)clear
{
    [_rep release];
    _rep = nil;
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect
{
    [[NSColor blackColor] set];
    NSRectFill(dirtyRect);
    if (!_rep) {
        return;
    }

    NSRect bounds = [self bounds];
    CGFloat w = [_rep pixelsWide];
    CGFloat h = [_rep pixelsHigh];
    CGFloat scale = MIN(NSWidth(bounds) / w, NSHeight(bounds) / h);
    NSRect dst = NSMakeRect(0, 0, floor(w * scale), floor(h * scale));
    dst.origin.x = floor(NSMidX(bounds) - NSWidth(dst) / 2.0);
    dst.origin.y = floor(NSMidY(bounds) - NSHeight(dst) / 2.0);
    // The bitmap itself, not an NSImage: that would cache the first frame
    // and show it for good
    [_rep drawInRect:dst];
}

@end

NSTextField *PlayerMakeLabel(NSFont *font)
{
    NSTextField *label = [[[NSTextField alloc] initWithFrame:NSZeroRect] autorelease];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setFont:font];
    [[label cell] setWraps:NO];
    [[label cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
    return label;
}

CGFloat PlayerLabelHeight(NSTextField *label, CGFloat width)
{
    // The cell does not wrap when asked for its size, so measure the text
    // in the width the cell leaves it and add back what the cell takes
    NSRect bounds = NSMakeRect(0, 0, width, METRICS_WIN_MAX_HEIGHT);
    NSRect title = [[label cell] titleRectForBounds:bounds];
    NSDictionary *attributes = [NSDictionary dictionaryWithObject:[label font] forKey:NSFontAttributeName];
    NSRect text = [[label stringValue] boundingRectWithSize:NSMakeSize(NSWidth(title), METRICS_WIN_MAX_HEIGHT)
                                                    options:NSStringDrawingUsesLineFragmentOrigin
                                                 attributes:attributes];
    CGFloat height = ceil(NSHeight(text)) + NSHeight(bounds) - NSHeight(title);
    return 2 * ceil(height / 2);
}

NSButton *PlayerMakePushButton(NSString *title)
{
    NSButton *button = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setFont:METRICS_FONT_SYSTEM_REGULAR_13];
    [button setTitle:title];
    NSDictionary *attributes = [NSDictionary dictionaryWithObject:METRICS_FONT_SYSTEM_REGULAR_13
                                                           forKey:NSFontAttributeName];
    CGFloat text = [title sizeWithAttributes:attributes].width;
    // An even width keeps the spacing in multiples of 2
    CGFloat width = MAX(METRICS_BUTTON_MIN_WIDTH, 2 * ceil((text + 2 * METRICS_SPACE_24) / 2));
    [button setFrameSize:NSMakeSize(width, METRICS_BUTTON_HEIGHT)];
    return button;
}

void PlayerFitPopUp(NSPopUpButton *popUp, CGFloat minWidth)
{
    // The cell's size holds the longest item, the arrows and the bezel
    CGFloat needed = ceil([[popUp cell] cellSize].width);
    CGFloat width = MAX(minWidth, 2 * ceil(needed / 2));
    [popUp setFrameSize:NSMakeSize(width, METRICS_BUTTON_HEIGHT)];
}

void PlayerPlaceDialog(NSWindow *dialog, NSWindow *over)
{
    NSRect parent = over ? [over frame] : [[NSScreen mainScreen] visibleFrame];
    NSRect frame = [dialog frame];
    [dialog setFrameOrigin:NSMakePoint(floor(NSMidX(parent) - NSWidth(frame) / 2),
                                       NSMaxY(parent) - METRICS_ICON_SIDE - NSHeight(frame))];
}

void PlayerLayoutVolumeRow(NSTextField *label, NSSlider *slider, NSButton *mute,
                           CGFloat sliderWidth, CGFloat midX, CGFloat y)
{
    /* Each control as wide as its own words: German says Volume and Mute
     * in longer words, which widths made for English cut short */
    CGFloat labelWidth = ceil([[label cell] cellSize].width);
    CGFloat muteWidth = ceil([[mute cell] cellSize].width);
    CGFloat width = labelWidth + METRICS_SPACE_8 + sliderWidth + METRICS_SPACE_8 + muteWidth;
    CGFloat x = floor(midX - width / 2.0);
    // The label and the checkbox centered on the slider's line
    CGFloat labelHeight = ceil([[label cell] cellSize].height);
    [label setFrame:NSMakeRect(x, y + floor((METRICS_BUTTON_HEIGHT - labelHeight) / 2.0),
                               labelWidth, labelHeight)];
    x += labelWidth + METRICS_SPACE_8;
    [slider setFrame:NSMakeRect(x, y, sliderWidth, METRICS_BUTTON_HEIGHT)];
    x += sliderWidth + METRICS_SPACE_8;
    [mute setFrame:NSMakeRect(x, y + floor((METRICS_BUTTON_HEIGHT - METRICS_RADIO_BUTTON_SIZE) / 2.0),
                              muteWidth, METRICS_RADIO_BUTTON_SIZE)];
}

@implementation PlayerTimelineView

@synthesize target = _target;
@synthesize action = _action;
@synthesize enabled = _enabled;

- (BOOL)isFlipped
{
    return NO;
}

- (void)setDuration:(NSTimeInterval)duration
{
    NSTimeInterval newDuration = MAX(duration, 0);
    // The position timer calls this ~4x/second; rebuilding the tooltip
    // rects every tick (remove them all, re-add ~a dozen) never lets
    // GNUstep's hover timer run long enough on a stable rect to show one -
    // only do it when the duration actually changes (typically once, when
    // it goes from unknown to known).
    if (newDuration != _duration) {
        _duration = newDuration;
        [self rebuildChapterToolTips];
    }
    [self setNeedsDisplay:YES];
}

- (void)setCurrentTime:(NSTimeInterval)seconds
{
    _currentTime = MAX(seconds, 0);
    [self setNeedsDisplay:YES];
}

- (void)setChapterTimes:(NSArray *)times titles:(NSArray *)titles
{
    if (_chapterTimes != times) {
        [_chapterTimes release];
        _chapterTimes = [times copy];
    }
    if (_chapterTitles != titles) {
        [_chapterTitles release];
        _chapterTitles = [titles copy];
    }
    [self rebuildChapterToolTips];
    [self setNeedsDisplay:YES];
}

- (void)setFrame:(NSRect)frame
{
    [super setFrame:frame];
    // Tooltip rects are positions along the track, which moves with it
    [self rebuildChapterToolTips];
}

// One tooltip rect per chapter tick, spanning the view's full height so
// hovering anywhere over the mark (not just its thin line) shows the title.
- (void)rebuildChapterToolTips
{
    [self removeAllToolTips];
    if (_duration <= 0 || [_chapterTimes count] == 0) {
        return;
    }
    NSRect track = [self trackRect];
    NSRect bounds = [self bounds];
    for (NSUInteger i = 0; i < [_chapterTimes count]; i++) {
        CGFloat x = [self xForTime:[[_chapterTimes objectAtIndex:i] doubleValue] inTrack:track];
        NSRect hitRect = NSMakeRect(x - 4.0, NSMinY(bounds), 8.0, NSHeight(bounds));
        [self addToolTipRect:hitRect owner:self userData:(void *)(uintptr_t)i];
    }
}

- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag
              point:(NSPoint)point userData:(void *)data
{
    NSUInteger index = (NSUInteger)(uintptr_t)data;
    if (index < [_chapterTitles count]) {
        return [_chapterTitles objectAtIndex:index];
    }
    return nil;
}

- (void)dealloc
{
    [_chapterTimes release];
    [_chapterTitles release];
    [super dealloc];
}

// The track: a thin rounded bar, inset from the view's own edges so the
// round playhead never clips.
- (NSRect)trackRect
{
    NSRect b = [self bounds];
    CGFloat trackHeight = 4.0;
    CGFloat inset = 6.0;
    return NSMakeRect(NSMinX(b) + inset, floor(NSMidY(b) - trackHeight / 2.0),
                       NSWidth(b) - 2 * inset, trackHeight);
}

- (CGFloat)xForTime:(NSTimeInterval)seconds inTrack:(NSRect)track
{
    if (_duration <= 0) {
        return NSMinX(track);
    }
    CGFloat fraction = MIN(MAX(seconds / _duration, 0.0), 1.0);
    return NSMinX(track) + fraction * NSWidth(track);
}

- (void)drawRect:(NSRect)dirtyRect
{
    NSRect track = [self trackRect];
    BOOL enabled = [self isEnabled];

    NSBezierPath *groove = [NSBezierPath bezierPathWithRoundedRect:track
                                                             xRadius:NSHeight(track) / 2.0
                                                             yRadius:NSHeight(track) / 2.0];
    [[NSColor colorWithCalibratedWhite:(enabled ? 0.55 : 0.75) alpha:1.0] setFill];
    [groove fill];

    if (_duration > 0) {
        CGFloat playedX = [self xForTime:_currentTime inTrack:track];
        NSRect playedRect = NSMakeRect(NSMinX(track), NSMinY(track),
                                        playedX - NSMinX(track), NSHeight(track));
        NSBezierPath *played = [NSBezierPath bezierPathWithRoundedRect:playedRect
                                                                 xRadius:NSHeight(track) / 2.0
                                                                 yRadius:NSHeight(track) / 2.0];
        [[NSColor selectedControlColor] setFill];
        [played fill];
    }

    // Chapter ticks: small vertical marks crossing the track, each one
    // taller than the track itself so they read against either fill color
    for (NSNumber *chapterTime in _chapterTimes) {
        CGFloat x = [self xForTime:[chapterTime doubleValue] inTrack:track];
        NSRect tick = NSMakeRect(x - 0.5, NSMinY(track) - 3, 1.0, NSHeight(track) + 6);
        [[NSColor colorWithCalibratedWhite:0.2 alpha:1.0] setFill];
        NSRectFill(tick);
    }

    // Playhead
    CGFloat headX = [self xForTime:_currentTime inTrack:track];
    CGFloat headSize = 10.0;
    NSRect head = NSMakeRect(headX - headSize / 2.0, NSMidY(track) - headSize / 2.0,
                              headSize, headSize);
    [[NSColor selectedControlColor] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:head] fill];
    [[NSColor colorWithCalibratedWhite:0.3 alpha:1.0] setStroke];
    NSBezierPath *headStroke = [NSBezierPath bezierPathWithOvalInRect:head];
    [headStroke setLineWidth:1.0];
    [headStroke stroke];
}

// Scrubbing: the playhead follows the mouse at once for feedback; -action
// fires only once, on mouse-up, the same "seek once, not per pixel of
// drag" rule PlayerController's plain time slider uses (decoding restarts
// at every seek).
- (void)updateCurrentTimeFromEvent:(NSEvent *)event
{
    if (_duration <= 0) {
        return;
    }
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    NSRect track = [self trackRect];
    CGFloat fraction = (NSWidth(track) > 0)
        ? (p.x - NSMinX(track)) / NSWidth(track) : 0.0;
    fraction = MIN(MAX(fraction, 0.0), 1.0);
    [self setCurrentTime:fraction * _duration];
}

- (void)mouseDown:(NSEvent *)event
{
    if (![self isEnabled]) {
        return;
    }
    [self updateCurrentTimeFromEvent:event];
}

- (void)mouseDragged:(NSEvent *)event
{
    if (![self isEnabled]) {
        return;
    }
    [self updateCurrentTimeFromEvent:event];
}

- (void)mouseUp:(NSEvent *)event
{
    if (![self isEnabled]) {
        return;
    }
    [self updateCurrentTimeFromEvent:event];
    [NSApp sendAction:[self action] to:[self target] from:self];
}

@end

@implementation PlayerContextTableView

@synthesize menuRow = _menuRow;

- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        _menuRow = -1;
        _pendingRow = -1;
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [super dealloc];
}

// Scrolled while the list has no height, a row ends up below the top by
// that much once it gets one: asked then, it is shown when laid out
- (BOOL)hasRoomForRows
{
    return NSHeight([[self superview] bounds]) >= [self rowHeight];
}

- (void)showRowFully:(NSInteger)row
{
    if (row < 0 || row >= [self numberOfRows]) {
        _pendingRow = -1;
        return;
    }
    if (![self hasRoomForRows]) {
        _pendingRow = row;
        return;
    }
    _pendingRow = -1;
    [self scrollRectToVisible:[self rectOfRow:row]];
}

- (void)viewDidMoveToSuperview
{
    [super viewDidMoveToSuperview];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center removeObserver:self name:NSViewFrameDidChangeNotification object:nil];
    NSView *clip = [self superview];
    if (clip) {
        [clip setPostsFrameChangedNotifications:YES];
        [center addObserver:self selector:@selector(clipFrameDidChange:)
                       name:NSViewFrameDidChangeNotification object:clip];
    }
}

- (void)clipFrameDidChange:(NSNotification *)note
{
    if (_pendingRow >= 0 && [self hasRoomForRows]) {
        [self showRowFully:_pendingRow];
    }
}

// NSTableView leaves -clickedRow alone on a right-click, so the menu
// would act on whatever was clicked or chosen before
- (NSMenu *)menuForEvent:(NSEvent *)event
{
    NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
    NSInteger row = [self rowAtPoint:point];
    _menuRow = row >= 0 && row < [self numberOfRows] ? row : -1;
    if (_menuRow < 0 || [self menu] == nil) {
        return nil;
    }
    [self selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)_menuRow] byExtendingSelection:NO];
    return [super menuForEvent:event];
}

@end

@implementation PlayerProgressCell

@synthesize progress = _progress;
@synthesize onSelection = _onSelection;

// A line of small text with the bar METRICS_NOTE_GAP under it, the two
// centered in the row together
static const CGFloat kProgressBarHeight = 4.0;

static CGFloat progressGroupHeight(void)
{
    return METRICS_SMALL_ROW_HEIGHT + METRICS_NOTE_GAP + kProgressBarHeight;
}

- (NSRect)textRectForFrame:(NSRect)frame flipped:(BOOL)flipped
{
    NSRect text = frame;
    CGFloat inset = floor((NSHeight(frame) - progressGroupHeight()) / 2.0);
    text.size.height = MIN(NSHeight(frame), METRICS_SMALL_ROW_HEIGHT);
    text.origin.y = flipped ? NSMinY(frame) + inset
                            : NSMaxY(frame) - inset - METRICS_SMALL_ROW_HEIGHT;
    return text;
}

- (NSRect)barRectForFrame:(NSRect)frame flipped:(BOOL)flipped
{
    NSRect text = [self textRectForFrame:frame flipped:flipped];
    // In line with the text, which the cell draws a little inside its frame
    NSRect bar = NSInsetRect(frame, METRICS_NOTE_GAP, 0);
    bar.size.height = kProgressBarHeight;
    bar.origin.y = flipped ? NSMaxY(text) + METRICS_NOTE_GAP
                           : NSMinY(text) - METRICS_NOTE_GAP - kProgressBarHeight;
    return bar;
}

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
    BOOL flipped = [view isFlipped];
    [super drawInteriorWithFrame:[self textRectForFrame:frame flipped:flipped] inView:view];

    // The bar's usual color is the selection's, so on a selected row it
    // takes the color the theme gives the text there while it draws
    NSColor *fill = _onSelection ? [self textColor] : [NSColor selectedControlColor];
    NSColor *track = _onSelection ? [fill colorWithAlphaComponent:0.35]
                                  : [NSColor colorWithCalibratedWhite:0.0 alpha:0.15];
    NSRect bar = [self barRectForFrame:frame flipped:flipped];
    [track set];
    NSRectFillUsingOperation(bar, NSCompositeSourceOver);
    bar.size.width = floor(NSWidth(bar) * MAX(0.0, MIN(1.0, _progress)));
    [fill set];
    NSRectFill(bar);
}

@end

NSRect PlayerSubwindowFrame(NSRect frame, BOOL hidden)
{
    if (hidden || NSWidth(frame) < 1 || NSHeight(frame) < 1) {
        return NSMakeRect(-2, -2, 1, 1);
    }
    return frame;
}
