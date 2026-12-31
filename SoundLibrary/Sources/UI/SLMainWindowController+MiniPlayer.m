/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPlayerWindow.h"
#import "SLMainWindowController+Private.h"
#import "SLPlaybackController.h"
#import "SLGlyphs.h"
#import "SLLayout.h"

static NSString *const kMiniShownKey = @"SoundLibraryMiniPlayerShown";
static const CGFloat kMiniWidth = 430;
// The display, with METRICS_SPACE_8 around it, sets the window's height
static const CGFloat kMiniDisplayHeight = 56;
static const CGFloat kMiniPlayDiameter = 30;
static const CGFloat kMiniSkipDiameter = 24;
static const CGFloat kMiniVolumeWidth = 64;

/// Quitting closes the windows too; that must not count as closing the
/// mini player, which should be back at the next launch
static BOOL quitting;

/// The mini player: the transport buttons, the volume and the display,
/// in a window small enough to keep open beside other work.  The main
/// window goes away while it is shown and comes back when it closes.
@implementation SLMainWindowController (MiniPlayer)

- (void)buildMiniPlayer
{
    CGFloat height = kMiniDisplayHeight + 2 * METRICS_SPACE_8;
    SLPlayerWindow *w = [[SLPlayerWindow alloc] initWithContentRect:NSMakeRect(0, 0, kMiniWidth, height)
                                              styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                        | NSMiniaturizableWindowMask
                                                backing:NSBackingStoreBuffered defer:NO];
    [w setPlayPauseTarget:self];
    [w setTitle:@"SoundLibrary"];
    [w setReleasedWhenClosed:NO];
    // Window > Mini Player switches to it; listed among the windows too,
    // it would be a second "SoundLibrary" next to the main window's
    [w setExcludedFromWindowsMenu:YES];
    [w center];
    [w setFrameAutosaveName:@"SoundLibraryMiniPlayer"];
    SLFitWindowKeepingPlace(w, NSMakeSize(kMiniWidth, height));
    SLBottomBarView *bar = [[SLBottomBarView alloc] initWithFrame:NSMakeRect(0, 0, kMiniWidth, height)];
    [w setContentView:bar];
    // Left to right, each centered on the window's middle: the buttons
    // METRICS_SPACE_8 apart like toolbar buttons, then the volume and the
    // display, set apart from them by METRICS_SPACE_12
    self.miniPrevious = [self transportButton:@"previous" diameter:kMiniSkipDiameter
                                       action:@selector(previousTrack:) toolTip:NSLocalizedString(@"Previous song", nil)];
    self.miniPlay = [self transportButton:@"play" diameter:kMiniPlayDiameter action:@selector(playPause:)
                                  toolTip:NSLocalizedString(@"Play", nil)];
    self.miniNext = [self transportButton:@"next" diameter:kMiniSkipDiameter action:@selector(nextTrack:)
                                  toolTip:NSLocalizedString(@"Next song", nil)];
    self.miniVolume = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, kMiniVolumeWidth, METRICS_SLIDER_HEIGHT)];
    [[self.miniVolume cell] setControlSize:NSSmallControlSize];
    [self.miniVolume setMinValue:0];
    [self.miniVolume setMaxValue:1];
    [self.miniVolume setContinuous:YES];
    [self.miniVolume setTarget:self];
    [self.miniVolume setAction:@selector(volumeChanged:)];
    [self.miniVolume setToolTip:NSLocalizedString(@"Volume", nil)];
    CGFloat x = METRICS_SPACE_8;
    NSArray *row = @[self.miniPrevious, self.miniPlay, self.miniNext, self.miniVolume];
    for (NSView *view in row) {
        [view setFrameOrigin:NSMakePoint(x, floor((height - NSHeight([view frame])) / 2))];
        [bar addSubview:view];
        BOOL buttonFollows = view == self.miniPrevious || view == self.miniPlay;
        x = NSMaxX([view frame]) + (buttonFollows ? METRICS_SPACE_8 : METRICS_SPACE_12);
    }
    self.miniDisplay = [[SLStatusDisplay alloc] initWithFrame:NSMakeRect(x, METRICS_SPACE_8,
                                                                         kMiniWidth - METRICS_SPACE_8 - x,
                                                                         kMiniDisplayHeight)];
    [self.miniDisplay setCompact:YES];
    [self.miniDisplay setDelegate:self];
    [bar addSubview:self.miniDisplay];
    self.miniWindow = w;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(miniPlayerWillClose:)
                                                 name:NSWindowWillCloseNotification object:w];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applicationWillQuit:)
                                                 name:NSApplicationWillTerminateNotification object:nil];
    // Only one of the two windows is open at a time. The main window can
    // come back by more ways than closing the mini player (Window >
    // SoundLibrary, the window list in the Window menu, which orders a
    // window front without asking us), and the mini player too, so each
    // one that becomes the key window puts the other away
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(mainWindowDidBecomeKey:)
                                                 name:NSWindowDidBecomeKeyNotification object:self.window];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(miniWindowDidBecomeKey:)
                                                 name:NSWindowDidBecomeKeyNotification object:w];
}

- (void)mainWindowDidBecomeKey:(NSNotification *)note
{
    if ([self.miniWindow isVisible]) {
        // orderOut, not close: closing would show the main window again
        [self.miniWindow orderOut:nil];
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:kMiniShownKey];
    }
}

- (void)miniWindowDidBecomeKey:(NSNotification *)note
{
    if ([self.window isVisible]) {
        [self.window orderOut:nil];
    }
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kMiniShownKey];
}

- (IBAction)toggleMiniPlayer:(id)sender
{
    if ([self.miniWindow isVisible]) {
        [self.miniWindow close];
        return;
    }
    if (self.miniWindow == nil) {
        [self buildMiniPlayer];
    }
    [self.miniVolume setFloatValue:[self.playback volume]];
    [self updateMiniPlayer:self.viewState];
    [self.window orderOut:nil];
    [self.miniWindow makeKeyAndOrderFront:nil];
    [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kMiniShownKey];
}

- (void)applicationWillQuit:(NSNotification *)note
{
    quitting = YES;
}

- (void)miniPlayerWillClose:(NSNotification *)note
{
    if (quitting) {
        return;
    }
    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:kMiniShownKey];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)restoreMiniPlayer
{
    if ([[NSUserDefaults standardUserDefaults] boolForKey:kMiniShownKey]) {
        [self toggleMiniPlayer:nil];
    }
}

- (void)updateMiniPlayer:(SLViewState *)s
{
    if (self.miniWindow == nil || s == nil) {
        return;
    }
    NSString *glyph = s.playShowsPause ? @"pause" : @"play";
    [self.miniPlay setImage:[SLGlyphs transportImage:glyph diameter:kMiniPlayDiameter pressed:NO]];
    [self.miniPlay setAlternateImage:[SLGlyphs transportImage:glyph diameter:kMiniPlayDiameter pressed:YES]];
    [self.miniPlay setToolTip:s.playTitle];
    [self.miniPlay setEnabled:s.playEnabled];
    [self.miniNext setEnabled:s.nextEnabled];
    [self.miniPrevious setEnabled:s.previousEnabled];
    [self.miniDisplay setTitle:s.displayTitle];
    [self.miniDisplay setSubtitle:s.displaySubtitle];
    [self.miniDisplay setElapsedText:s.elapsedText];
    [self.miniDisplay setRemainingText:s.remainingText];
    [self.miniDisplay setShowsPosition:s.showsPosition];
    [self.miniDisplay setSeekEnabled:s.seekEnabled];
    [self.miniDisplay setMaxValue:s.seekMax];
    [self.miniDisplay setValue:s.seekValue];
}

@end
