/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLMainWindowController+Private.h"
#import "SLPlaybackController.h"
#import "SLGlyphs.h"

static NSString *const kMiniShownKey = @"SoundLibraryMiniPlayerShown";
static const CGFloat kMiniWidth = 430;
static const CGFloat kMiniHeight = 56;

/// Quitting closes the windows too; that must not count as closing the
/// mini player, which should be back at the next launch
static BOOL quitting;

/// The mini player: the transport buttons, the volume and the display,
/// in a window small enough to keep open beside other work.  The main
/// window goes away while it is shown and comes back when it closes.
@implementation SLMainWindowController (MiniPlayer)

- (void)buildMiniPlayer
{
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(200, 600, kMiniWidth, kMiniHeight)
                                              styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                        | NSMiniaturizableWindowMask
                                                backing:NSBackingStoreBuffered defer:NO];
    [w setTitle:@"SoundLibrary"];
    [w setReleasedWhenClosed:NO];
    [w setFrameAutosaveName:@"SoundLibraryMiniPlayer"];
    SLBottomBarView *bar = [[SLBottomBarView alloc] initWithFrame:NSMakeRect(0, 0, kMiniWidth, kMiniHeight)];
    [w setContentView:bar];

    self.miniPrevious = [self transportButton:@"previous" diameter:24 action:@selector(previousTrack:)
                                      toolTip:@"Previous song"];
    [self.miniPrevious setFrameOrigin:NSMakePoint(10, 16)];
    self.miniPlay = [self transportButton:@"play" diameter:30 action:@selector(playPause:) toolTip:@"Play"];
    [self.miniPlay setFrameOrigin:NSMakePoint(37, 13)];
    self.miniNext = [self transportButton:@"next" diameter:24 action:@selector(nextTrack:)
                                  toolTip:@"Next song"];
    [self.miniNext setFrameOrigin:NSMakePoint(70, 16)];
    [bar addSubview:self.miniPrevious];
    [bar addSubview:self.miniPlay];
    [bar addSubview:self.miniNext];

    self.miniVolume = [[NSSlider alloc] initWithFrame:NSMakeRect(102, 19, 64, 18)];
    [[self.miniVolume cell] setControlSize:NSSmallControlSize];
    [self.miniVolume setMinValue:0];
    [self.miniVolume setMaxValue:1];
    [self.miniVolume setContinuous:YES];
    [self.miniVolume setTarget:self];
    [self.miniVolume setAction:@selector(volumeChanged:)];
    [self.miniVolume setToolTip:@"Volume"];
    [bar addSubview:self.miniVolume];

    self.miniDisplay = [[SLStatusDisplay alloc] initWithFrame:NSMakeRect(176, 6, kMiniWidth - 186, kMiniHeight - 12)];
    [self.miniDisplay setCompact:YES];
    [self.miniDisplay setDelegate:self];
    [bar addSubview:self.miniDisplay];

    self.miniWindow = w;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(miniPlayerWillClose:)
                                                 name:NSWindowWillCloseNotification object:w];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applicationWillQuit:)
                                                 name:NSApplicationWillTerminateNotification object:nil];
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
    [self.miniPlay setImage:[SLGlyphs transportImage:glyph diameter:30 pressed:NO]];
    [self.miniPlay setAlternateImage:[SLGlyphs transportImage:glyph diameter:30 pressed:YES]];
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
