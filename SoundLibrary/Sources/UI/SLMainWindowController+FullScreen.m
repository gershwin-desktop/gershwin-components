/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLMainWindowController+Private.h"
#import "SLPlaybackController.h"
#import "SLGlyphs.h"
#import "SLLayout.h"
#import "SLStatusDisplay.h"
#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xlib.h>
#include <X11/Xatom.h>

static const CGFloat kStageDisplayWidth = 440;
static const CGFloat kStageDisplayHeight = 56;
static const CGFloat kStagePlayDiameter = 38;
static const CGFloat kStageSkipDiameter = 30;
// The caption and the row of controls under the covers
static const CGFloat kStageCaptionHeight = 44;
static const CGFloat kStageBottomHeight = kStageDisplayHeight + 2 * METRICS_SPACE_20 + kStageCaptionHeight;

/// The black stage the covers are shown on in full screen.  It covers the
/// whole window, so nothing of the window shows around the covers.
@interface SLFullScreenStage : NSView
@end

@implementation SLFullScreenStage

- (BOOL)isOpaque
{
    return YES;
}

- (void)drawRect:(NSRect)rect
{
    // Black like the carousel above, lifting a little towards the bottom
    // where the controls are, as if lit from below; the top of the strip
    // meets the carousel without a seam
    [[NSColor blackColor] set];
    NSRectFill(rect);
    NSRect strip = [self bounds];
    strip.size.height = kStageBottomHeight;
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:0.14 alpha:1]
                                                  endingColor:[NSColor blackColor]];
    [g drawInRect:strip angle:90];
}

// Clicks on the empty stage must not reach the window's views beneath
- (void)mouseDown:(NSEvent *)event
{
}

@end

#pragma mark - Window manager

static BOOL XWindowOf(NSWindow *window, Display **display, Window *xid)
{
    GSDisplayServer *server = GSServerForWindow(window);
    *display = (Display *)[server serverDevice];
    *xid = (Window)(uintptr_t)[server windowDevice:[window windowNumber]];
    return *display != NULL && *xid != 0;
}

// Whether the window manager lists full screen among what it does
// (_NET_SUPPORTED); without one, the window is made as big as the screen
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
    unsigned long count = 0, remaining = 0;
    unsigned char *data = NULL;
    BOOL found = NO;
    if (XGetWindowProperty(display, DefaultRootWindow(display), supported, 0, 65536, False, XA_ATOM,
                           &type, &format, &count, &remaining, &data) == Success && data) {
        const Atom *atoms = (const Atom *)data;
        for (unsigned long i = 0; i < count && !found; i++) {
            found = atoms[i] == fullScreen;
        }
        XFree(data);
    }
    return found;
}

// Asks the window manager to show the window on the whole screen, above
// the menu bar and without a title bar, or to bring it back (EWMH)
static void AskForFullScreen(NSWindow *window, BOOL on)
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
    event.xclient.data.l[0] = on ? 1 : 0;   // add, remove
    event.xclient.data.l[1] = XInternAtom(display, "_NET_WM_STATE_FULLSCREEN", False);
    event.xclient.data.l[3] = 1;   // the request comes from an application
    XSendEvent(display, DefaultRootWindow(display), False,
               SubstructureRedirectMask | SubstructureNotifyMask, &event);
    XFlush(display);
}

@implementation SLMainWindowController (FullScreen)

- (BOOL)canShowFullScreen
{
    // The covers come from the source's albums, podcasts or stations
    return [self.window isVisible] && self.miniWindow.isVisible == NO;
}

- (IBAction)toggleFullScreen:(id)sender
{
    if (self.fullScreen) {
        [self leaveFullScreen];
    } else if ([self canShowFullScreen]) {
        [self enterFullScreen];
    }
}

- (void)buildStage
{
    NSView *content = [self.window contentView];
    SLFullScreenStage *stage = [[SLFullScreenStage alloc] initWithFrame:[content bounds]];
    [stage setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    NSTextField *caption = SLMakeLabel(@"", [NSFont boldSystemFontOfSize:15]);
    [caption setAlignment:NSCenterTextAlignment];
    [caption setTextColor:[NSColor colorWithCalibratedWhite:0.92 alpha:1]];
    [[caption cell] setWraps:YES];
    [stage addSubview:caption];
    self.fullScreenCaption = caption;

    self.fullScreenPrevious = [self transportButton:@"previous" diameter:kStageSkipDiameter
                                             action:@selector(previousTrack:) toolTip:NSLocalizedString(@"Previous song", nil)];
    self.fullScreenPlay = [self transportButton:@"play" diameter:kStagePlayDiameter
                                         action:@selector(playPause:) toolTip:NSLocalizedString(@"Play", nil)];
    self.fullScreenNext = [self transportButton:@"next" diameter:kStageSkipDiameter
                                         action:@selector(nextTrack:) toolTip:NSLocalizedString(@"Next song", nil)];
    self.fullScreenExit = [self transportButton:@"exitFullScreen" diameter:kStageSkipDiameter
                                         action:@selector(toggleFullScreen:) toolTip:NSLocalizedString(@"Leave full screen", nil)];
    self.fullScreenDisplay = [[SLStatusDisplay alloc] initWithFrame:NSMakeRect(0, 0, kStageDisplayWidth,
                                                                               kStageDisplayHeight)];
    [self.fullScreenDisplay setDelegate:self];
    for (NSView *v in @[self.fullScreenPrevious, self.fullScreenPlay, self.fullScreenNext,
                        self.fullScreenDisplay, self.fullScreenExit]) {
        [stage addSubview:v];
    }
    self.fullScreenStage = stage;
}

// The covers fill the stage above a caption naming the one in front, and
// a row of the transport, the display and the button that leaves, all
// centered as a group
- (void)layoutStage
{
    NSRect b = [self.fullScreenStage bounds];
    CGFloat rowY = METRICS_SPACE_20;
    CGFloat rowMid = rowY + kStageDisplayHeight / 2;
    NSArray *row = @[self.fullScreenPrevious, self.fullScreenPlay, self.fullScreenNext,
                     self.fullScreenDisplay, self.fullScreenExit];
    CGFloat width = 0;
    for (NSView *v in row) {
        width += NSWidth([v frame]);
    }
    // The buttons METRICS_SPACE_8 apart, the display METRICS_SPACE_20 from them
    width += 2 * METRICS_SPACE_8 + 2 * METRICS_SPACE_20;
    CGFloat x = floor(NSMidX(b) - width / 2);
    for (NSView *v in row) {
        [v setFrameOrigin:NSMakePoint(x, floor(rowMid - NSHeight([v frame]) / 2))];
        BOOL nearDisplay = v == self.fullScreenNext || v == self.fullScreenDisplay;
        x = NSMaxX([v frame]) + (nearDisplay ? METRICS_SPACE_20 : METRICS_SPACE_8);
    }
    CGFloat captionY = rowY + kStageDisplayHeight + METRICS_SPACE_20;
    [self.fullScreenCaption setFrame:NSMakeRect(METRICS_SPACE_20, captionY, NSWidth(b) - 2 * METRICS_SPACE_20,
                                                kStageCaptionHeight)];
    // Square covers look best a little higher than the middle
    CGFloat top = METRICS_SPACE_20;
    NSRect flow = NSMakeRect(0, kStageBottomHeight, NSWidth(b), MAX(1, NSHeight(b) - kStageBottomHeight - top));
    [self.flowView setFrame:flow];
    NSOpenGLContext *gl = [self.flowView openGLContext];
    if ([gl view] == self.flowView) {
        [gl makeCurrentContext];
        [self.flowView update];
        [self.flowView reshape];
    }
    [self.flowView setNeedsDisplay:YES];
}

- (void)stageFrameChanged:(NSNotification *)note
{
    [self layoutStage];
}

- (void)enterFullScreen
{
    if (self.fullScreen) {
        return;
    }
    if (self.fullScreenStage == nil) {
        [self buildStage];
    }
    self.fullScreen = YES;
    self.viewModeBeforeFullScreen = self.viewMode;
    self.frameBeforeFullScreen = [self.window frame];
    self.toolbarShownBeforeFullScreen = [[self.window toolbar] isVisible];

    // The covers are what full screen shows: the source goes to Album Flow
    // for the time being, and back to its own view after
    if (self.viewMode != SLViewModeFlow) {
        [self showAsFlow:nil];
    }
    [[self.window toolbar] setVisible:NO];
    self.windowManagerFullScreen = WindowManagerDoesFullScreen(self.window);
    if (self.windowManagerFullScreen) {
        AskForFullScreen(self.window, YES);
    } else {
        // Without a window manager that does it, the window covers the screen
        [self.window setFrame:[[self.window screen] ?: [NSScreen mainScreen] frame] display:YES];
    }
    [self.window setShowsResizeIndicator:NO];

    NSView *content = [self.window contentView];
    // GNUstep does not keep overlapping siblings in order as they redraw:
    // the views of the window are hidden while the stage is up
    for (NSView *v in [content subviews]) {
        [v setHidden:YES];
    }
    [self.fullScreenStage setFrame:[content bounds]];
    [content addSubview:self.fullScreenStage];
    // The carousel draws into an X window of its own, placed by its view:
    // it moves onto the stage, above everything else in the window
    [self.flowView removeFromSuperview];
    [self.fullScreenStage addSubview:self.flowView];
    // Weak: the flow view belongs to this controller
    __weak SLMainWindowController *weakSelf = self;
    [(SLFlowView *)self.flowView setEscaped:^{
        [weakSelf leaveFullScreen];
    }];
    // Quitting in full screen must not leave the window's saved frame, or
    // its view, as full screen had them
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(quitInFullScreen:)
                                                 name:NSApplicationWillTerminateNotification object:nil];
    [self.fullScreenStage setPostsFrameChangedNotifications:YES];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(stageFrameChanged:)
                                                 name:NSViewFrameDidChangeNotification
                                               object:self.fullScreenStage];
    [self layoutStage];
    [self updateFullScreen:self.viewState];
    [self updateFullScreenCaption];
    [self.window makeFirstResponder:self.flowView];
    // The stage replaces the whole window at once, not view by view
    [self.window display];
    [self.fullScreenButton setImage:[SLGlyphs imageNamed:@"exitFullScreen" size:14 color:nil]];
}

- (void)leaveFullScreen
{
    if (!self.fullScreen) {
        return;
    }
    self.fullScreen = NO;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSViewFrameDidChangeNotification
                                                  object:self.fullScreenStage];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSApplicationWillTerminateNotification
                                                  object:nil];
    [(SLFlowView *)self.flowView setEscaped:nil];
    [self.flowView removeFromSuperview];
    [self.contentPane addSubview:self.flowView];
    [self.fullScreenStage removeFromSuperview];
    for (NSView *v in [[self.window contentView] subviews]) {
        [v setHidden:NO];
    }

    if (self.windowManagerFullScreen) {
        AskForFullScreen(self.window, NO);
    } else {
        [self.window setFrame:self.frameBeforeFullScreen display:YES];
    }
    [self.window setShowsResizeIndicator:YES];
    [[self.window toolbar] setVisible:self.toolbarShownBeforeFullScreen];
    if (self.viewModeBeforeFullScreen != SLViewModeFlow) {
        [self setViewModeTo:self.viewModeBeforeFullScreen];
    }
    // The flow goes back to its place in the pane
    [self.flowView setFrame:NSMakeRect(-2, -2, 1, 1)];
    [self layoutContent];
    [self.fullScreenButton setImage:[SLGlyphs imageNamed:@"fullScreen" size:14 color:nil]];
}

- (void)quitInFullScreen:(NSNotification *)note
{
    [self leaveFullScreen];
    [self.window saveFrameUsingName:@"SoundLibraryMainWindow"];
}

- (void)updateFullScreen:(SLViewState *)s
{
    if (!self.fullScreen || s == nil) {
        return;
    }
    NSString *glyph = s.playShowsPause ? @"pause" : @"play";
    [self.fullScreenPlay setImage:[SLGlyphs transportImage:glyph diameter:kStagePlayDiameter pressed:NO]];
    [self.fullScreenPlay setAlternateImage:[SLGlyphs transportImage:glyph diameter:kStagePlayDiameter
                                                            pressed:YES]];
    [self.fullScreenPlay setToolTip:s.playTitle];
    [self.fullScreenPlay setEnabled:s.playEnabled];
    [self.fullScreenNext setEnabled:s.nextEnabled];
    [self.fullScreenPrevious setEnabled:s.previousEnabled];
    SLStatusDisplay *d = self.fullScreenDisplay;
    [d setTitle:s.displayTitle];
    [d setSubtitle:s.displaySubtitle];
    [d setElapsedText:s.elapsedText];
    [d setRemainingText:s.remainingText];
    [d setShowsPosition:s.showsPosition];
    [d setSeekEnabled:s.seekEnabled];
    [d setMaxValue:s.seekMax];
    [d setValue:s.seekValue];
}

- (void)updateFullScreenCaption
{
    if (!self.fullScreen) {
        return;
    }
    // The same two lines the window shows under the covers: the album in
    // bold, its artist dimmer below
    NSArray *lines = [[self.flowCaption stringValue] ?: @"" componentsSeparatedByString:@"\n"];
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    [style setAlignment:NSCenterTextAlignment];
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:lines[0] attributes:@{
        NSFontAttributeName: [NSFont boldSystemFontOfSize:15],
        NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.95 alpha:1],
        NSParagraphStyleAttributeName: style}]];
    if ([lines count] > 1 && [lines[1] length] > 0) {
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:
            [@"\n" stringByAppendingString:lines[1]] attributes:@{
            NSFontAttributeName: [NSFont systemFontOfSize:12],
            NSForegroundColorAttributeName: [NSColor colorWithCalibratedWhite:0.62 alpha:1],
            NSParagraphStyleAttributeName: style}]];
    }
    [self.fullScreenCaption setAttributedStringValue:text];
}

@end
