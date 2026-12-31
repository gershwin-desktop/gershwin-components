/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLPlayerWindow.h"
#import "SLMainWindowController+Private.h"
#import "SLPlaybackController.h"
#import "SLLibraryStore.h"
#import "SLGlyphs.h"
#import "SLLayout.h"

static const CGFloat kArtSize = 400;
// The transport buttons, larger than the toolbar's, which a toolbar
// limits in height
static const CGFloat kNowPlayDiameter = 38;
static const CGFloat kNowSkipDiameter = 30;

/// A dark backdrop that lets the artwork stand out.
@interface SLNowPlayingBackdrop : NSView
@end

@implementation SLNowPlayingBackdrop

- (void)drawRect:(NSRect)dirty
{
    NSGradient *g = [[NSGradient alloc]
        initWithStartingColor:[NSColor colorWithCalibratedWhite:0.06 alpha:1]
                  endingColor:[NSColor colorWithCalibratedWhite:0.20 alpha:1]];
    [g drawInRect:[self bounds] angle:90];
}

@end

@implementation SLArtworkView

- (void)mouseDown:(NSEvent *)event
{
    if ([event clickCount] == 1 && [self action] != NULL) {
        [self sendAction:[self action] to:[self target]];
    }
}

@end

static NSTextField *nowPlayingLabel(NSFont *font, NSColor *color)
{
    NSTextField *f = SLMakeLabel(@"", font);
    [f setFrameSize:NSMakeSize(kArtSize, NSHeight([f frame]))];
    [f setAlignment:NSCenterTextAlignment];
    [f setTextColor:color];
    [[f cell] setWraps:NO];
    [[f cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    [f setAutoresizingMask:NSViewWidthSizable];
    return f;
}

/// The Now Playing window: the artwork of the song that plays, large,
/// with its name, artist and album, the time and the transport buttons.
@implementation SLMainWindowController (NowPlaying)

- (void)buildNowPlaying
{
    NSTextField *title = nowPlayingLabel(METRICS_FONT_SYSTEM_BOLD_13, [NSColor whiteColor]);
    NSTextField *detail = nowPlayingLabel(METRICS_FONT_SYSTEM_REGULAR_13,
                                          [NSColor colorWithCalibratedWhite:0.75 alpha:1]);
    NSTextField *time = nowPlayingLabel(METRICS_FONT_SYSTEM_REGULAR_11,
                                        [NSColor colorWithCalibratedWhite:0.6 alpha:1]);
    NSButton *previous = [self transportButton:@"previous" diameter:kNowSkipDiameter
                                        action:@selector(previousTrack:) toolTip:NSLocalizedString(@"Previous song", nil)];
    NSButton *play = [self transportButton:@"play" diameter:kNowPlayDiameter action:@selector(playPause:)
                                   toolTip:NSLocalizedString(@"Play", nil)];
    NSButton *next = [self transportButton:@"next" diameter:kNowSkipDiameter action:@selector(nextTrack:)
                                   toolTip:NSLocalizedString(@"Next song", nil)];

    // From the bottom: the buttons, the three lines of text, the artwork
    // with as much space around it at the top as at the sides
    CGFloat margin = METRICS_CONTENT_SIDE_MARGIN;
    CGFloat width = kArtSize + 2 * margin;
    CGFloat buttonsY = METRICS_CONTENT_BOTTOM_MARGIN;
    CGFloat timeY = buttonsY + kNowPlayDiameter + METRICS_SPACE_16;
    CGFloat detailY = timeY + NSHeight([time frame]) + METRICS_TITLE_MESSAGE_GAP;
    CGFloat titleY = detailY + NSHeight([detail frame]) + METRICS_TITLE_MESSAGE_GAP;
    CGFloat artY = titleY + NSHeight([title frame]) + METRICS_SPACE_16;
    CGFloat height = artY + kArtSize + margin;

    SLPlayerWindow *w = [[SLPlayerWindow alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                              styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                        | NSMiniaturizableWindowMask
                                                backing:NSBackingStoreBuffered defer:NO];
    [w setPlayPauseTarget:self];
    [w setTitle:NSLocalizedString(@"Now Playing", nil)];
    [w setReleasedWhenClosed:NO];
    [w center];
    [w setFrameAutosaveName:@"SoundLibraryNowPlaying"];
    SLFitWindowKeepingPlace(w, NSMakeSize(width, height));
    NSView *v = [[SLNowPlayingBackdrop alloc] initWithFrame:NSMakeRect(0, 0, width, height)];
    [w setContentView:v];

    NSImageView *art = [[NSImageView alloc] initWithFrame:NSMakeRect(margin, artY, kArtSize, kArtSize)];
    [art setImageScaling:NSImageScaleProportionallyUpOrDown];
    [art setImageFrameStyle:NSImageFrameNone];
    [v addSubview:art];

    [title setFrameOrigin:NSMakePoint(margin, titleY)];
    [detail setFrameOrigin:NSMakePoint(margin, detailY)];
    [time setFrameOrigin:NSMakePoint(margin, timeY)];
    [v addSubview:title];
    [v addSubview:detail];
    [v addSubview:time];

    // Centered on the play button, METRICS_SPACE_8 apart like toolbar buttons
    CGFloat playX = floor((width - kNowPlayDiameter) / 2);
    CGFloat skipY = buttonsY + floor((kNowPlayDiameter - kNowSkipDiameter) / 2);
    [play setFrameOrigin:NSMakePoint(playX, buttonsY)];
    [previous setFrameOrigin:NSMakePoint(playX - METRICS_SPACE_8 - kNowSkipDiameter, skipY)];
    [next setFrameOrigin:NSMakePoint(playX + kNowPlayDiameter + METRICS_SPACE_8, skipY)];
    [v addSubview:previous];
    [v addSubview:play];
    [v addSubview:next];

    self.nowWindow = w;
    self.nowArtwork = art;
    self.nowTitle = title;
    self.nowDetail = detail;
    self.nowTime = time;
    self.nowPrevious = previous;
    self.nowPlay = play;
    self.nowNext = next;
}

- (IBAction)showNowPlaying:(id)sender
{
    if (self.nowWindow == nil) {
        [self buildNowPlaying];
    }
    [self.nowWindow makeKeyAndOrderFront:nil];
    [self updateNowPlaying:self.viewState];
}

- (void)updateNowPlaying:(SLViewState *)s
{
    if (![self.nowWindow isVisible] || s == nil) {
        return;
    }
    NSString *glyph = s.playShowsPause ? @"pause" : @"play";
    [self.nowPlay setImage:[SLGlyphs transportImage:glyph diameter:kNowPlayDiameter pressed:NO]];
    [self.nowPlay setAlternateImage:[SLGlyphs transportImage:glyph diameter:kNowPlayDiameter pressed:YES]];
    [self.nowPlay setToolTip:s.playTitle];
    [self.nowPlay setEnabled:s.playEnabled];
    [self.nowNext setEnabled:s.nextEnabled];
    [self.nowPrevious setEnabled:s.previousEnabled];

    [self.nowTitle setStringValue:s.displayTitle ?: @""];
    // The rotating subtitle carries errors and "Buffering..."; show it
    // when it says something the artist and album do not
    NSString *detail = s.detailLine;
    if (s.displaySubtitle != nil && [detail rangeOfString:s.displaySubtitle].location == NSNotFound) {
        detail = s.displaySubtitle;
    }
    [self.nowDetail setStringValue:detail ?: @""];
    [self.nowTime setStringValue:s.showsPosition && [s.elapsedText length] > 0
        ? [NSString stringWithFormat:@"%@  /  %@", s.elapsedText, s.remainingText ?: @""] : @""];

    SLTrack *track = [self.playback currentTrack];
    NSImage *image = track ? [self.store artworkForTrack:track] : nil;
    image = image ?: [self.store placeholderArtwork];
    if ([self.nowArtwork image] != image) {
        [self.nowArtwork setImage:image];
    }
}

@end
