/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLMainWindowController+Private.h"
#import "SLPlaybackController.h"
#import "SLLibraryStore.h"
#import "SLGlyphs.h"

static const CGFloat kNowWidth = 460;
static const CGFloat kNowHeight = 600;
static const CGFloat kArtSize = 400;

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

static NSTextField *nowPlayingLabel(NSRect frame, NSFont *font, NSColor *color)
{
    NSTextField *f = [[NSTextField alloc] initWithFrame:frame];
    [f setEditable:NO];
    [f setSelectable:NO];
    [f setBordered:NO];
    [f setBezeled:NO];
    [f setDrawsBackground:NO];
    [f setAlignment:NSCenterTextAlignment];
    [f setFont:font];
    [f setTextColor:color];
    [[f cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    [f setAutoresizingMask:NSViewWidthSizable];
    return f;
}

/// The Now Playing window: the artwork of the song that plays, large,
/// with its name, artist and album, the time and the transport buttons.
@implementation SLMainWindowController (NowPlaying)

- (void)buildNowPlaying
{
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(240, 120, kNowWidth, kNowHeight)
                                              styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                        | NSMiniaturizableWindowMask
                                                backing:NSBackingStoreBuffered defer:NO];
    [w setTitle:@"Now Playing"];
    [w setReleasedWhenClosed:NO];
    [w setFrameAutosaveName:@"SoundLibraryNowPlaying"];
    NSView *v = [[SLNowPlayingBackdrop alloc] initWithFrame:NSMakeRect(0, 0, kNowWidth, kNowHeight)];
    [w setContentView:v];

    CGFloat margin = (kNowWidth - kArtSize) / 2;
    NSImageView *art = [[NSImageView alloc] initWithFrame:NSMakeRect(margin, kNowHeight - margin - kArtSize,
                                                                     kArtSize, kArtSize)];
    [art setImageScaling:NSImageScaleProportionallyUpOrDown];
    [art setImageFrameStyle:NSImageFrameNone];
    [v addSubview:art];

    CGFloat y = kNowHeight - margin - kArtSize - 40;
    NSTextField *title = nowPlayingLabel(NSMakeRect(margin, y, kArtSize, 24),
                                         [NSFont boldSystemFontOfSize:17], [NSColor whiteColor]);
    y -= 22;
    NSTextField *detail = nowPlayingLabel(NSMakeRect(margin, y, kArtSize, 18), [NSFont systemFontOfSize:13],
                                          [NSColor colorWithCalibratedWhite:0.75 alpha:1]);
    y -= 22;
    NSTextField *time = nowPlayingLabel(NSMakeRect(margin, y, kArtSize, 16), [NSFont systemFontOfSize:11],
                                        [NSColor colorWithCalibratedWhite:0.6 alpha:1]);
    [v addSubview:title];
    [v addSubview:detail];
    [v addSubview:time];

    NSButton *previous = [self transportButton:@"previous" diameter:30 action:@selector(previousTrack:)
                                       toolTip:@"Previous song"];
    NSButton *play = [self transportButton:@"play" diameter:38 action:@selector(playPause:) toolTip:@"Play"];
    NSButton *next = [self transportButton:@"next" diameter:30 action:@selector(nextTrack:)
                                   toolTip:@"Next song"];
    CGFloat center = kNowWidth / 2;
    [play setFrameOrigin:NSMakePoint(center - 19, 18)];
    [previous setFrameOrigin:NSMakePoint(center - 19 - 44, 22)];
    [next setFrameOrigin:NSMakePoint(center + 19 + 14, 22)];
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
    [self.nowPlay setImage:[SLGlyphs transportImage:glyph diameter:38 pressed:NO]];
    [self.nowPlay setAlternateImage:[SLGlyphs transportImage:glyph diameter:38 pressed:YES]];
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
