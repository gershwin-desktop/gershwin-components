/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLEpisodeNotesPanel.h"
#import "SLFormat.h"
#import "PodcastEpisode.h"
#import "PodcastNotesText.h"
#import "AppearanceMetrics.h"

static const CGFloat kWidth = 440;
static const CGFloat kHeight = 420;
// Small enough for a corner of the screen, with room for a few lines
static const CGFloat kMinWidth = 300;
static const CGFloat kMinHeight = 220;

@implementation SLEpisodeNotesPanel
{
    NSPanel *_panel;
    NSTextField *_title;
    NSTextField *_show;
    NSTextField *_info;
    NSTextView *_notes;
}

- (NSTextField *)labelWithFont:(NSFont *)font frame:(NSRect)frame
{
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    [label setEditable:NO];
    [label setSelectable:YES];
    [label setBordered:NO];
    [label setDrawsBackground:NO];
    [label setFont:font];
    [[label cell] setLineBreakMode:NSLineBreakByTruncatingTail];
    [label setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    return label;
}

- (instancetype)init
{
    if ((self = [super init])) {
        _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, kWidth, kHeight)
                                            styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                      | NSResizableWindowMask | NSUtilityWindowMask
                                              backing:NSBackingStoreBuffered defer:YES];
        [_panel setTitle:NSLocalizedString(@"Episode Info", nil)];
        [_panel setReleasedWhenClosed:NO];
        [_panel setHidesOnDeactivate:YES];
        [_panel setMinSize:NSMakeSize(kMinWidth, kMinHeight)];
        [_panel setFrameAutosaveName:@"SoundLibraryEpisodeInfo"];
        NSView *content = [_panel contentView];
        // The title in the emphasized system font; the show and the facts
        // under it in the small one, as informative text
        CGFloat left = METRICS_CONTENT_SIDE_MARGIN;
        CGFloat width = kWidth - 2 * left;
        CGFloat y = kHeight - METRICS_CONTENT_TOP_MARGIN - METRICS_ROW_HEIGHT;
        _title = [self labelWithFont:METRICS_FONT_SYSTEM_BOLD_13 frame:NSMakeRect(left, y, width, METRICS_ROW_HEIGHT)];
        y -= METRICS_SMALL_ROW_HEIGHT;
        _show = [self labelWithFont:METRICS_FONT_SYSTEM_REGULAR_11
                              frame:NSMakeRect(left, y, width, METRICS_SMALL_ROW_HEIGHT)];
        [_show setTextColor:[NSColor darkGrayColor]];
        y -= METRICS_SMALL_ROW_HEIGHT;
        _info = [self labelWithFont:METRICS_FONT_SYSTEM_REGULAR_11
                              frame:NSMakeRect(left, y, width, METRICS_SMALL_ROW_HEIGHT)];
        [_info setTextColor:[NSColor darkGrayColor]];
        y -= METRICS_SPACE_8;
        [content addSubview:_title];
        [content addSubview:_show];
        [content addSubview:_info];

        CGFloat bottom = METRICS_CONTENT_BOTTOM_MARGIN;
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(left, bottom, width, y - bottom)];
        [scroll setHasVerticalScroller:YES];
        [scroll setBorderType:NSBezelBorder];
        [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        NSSize size = [scroll contentSize];
        _notes = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
        [_notes setEditable:NO];
        [_notes setSelectable:YES];
        [_notes setRichText:YES];
        [_notes setTextContainerInset:NSMakeSize(4, 4)];
        [_notes setVerticallyResizable:YES];
        [_notes setHorizontallyResizable:NO];
        [_notes setAutoresizingMask:NSViewWidthSizable];
        [[_notes textContainer] setWidthTracksTextView:YES];
        [_notes setDelegate:self];
        [scroll setDocumentView:_notes];
        [content addSubview:scroll];
        [_panel center];
    }
    return self;
}

- (NSPanel *)panel
{
    return _panel;
}

- (BOOL)isVisible
{
    return [_panel isVisible];
}

- (void)showEpisode:(PodcastEpisode *)episode showName:(NSString *)showName size:(long long)size
{
    [_title setStringValue:episode ? (episode.title ?: @"") : NSLocalizedString(@"No Episode Chosen", nil)];
    [_show setStringValue:showName ?: @""];

    NSMutableArray *facts = [NSMutableArray array];
    if (episode.pubDate) {
        [facts addObject:[NSDateFormatter localizedStringFromDate:episode.pubDate
                                                        dateStyle:NSDateFormatterLongStyle
                                                        timeStyle:NSDateFormatterNoStyle]];
    } else if ([episode.pubDateString length] > 0) {
        [facts addObject:episode.pubDateString];
    }
    if ([episode durationSeconds] > 0) {
        [facts addObject:SLFormatTime([episode durationSeconds])];
    }
    if (size > 0) {
        [facts addObject:SLFormatSize(size)];
    }
    [_info setStringValue:[facts componentsJoinedByString:@"  \u00b7  "]];

    NSString *html = [episode.notesHTML length] > 0 ? episode.notesHTML : episode.summary;
    // In the small system font, as Player shows an episode's notes
    NSDictionary *plain = @{NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_11,
                            NSForegroundColorAttributeName: [NSColor blackColor]};
    NSAttributedString *shown = PodcastNotesAttributedString(html, plain);
    if ([shown length] == 0 && episode) {
        shown = [[NSAttributedString alloc] initWithString:NSLocalizedString(@"This episode has no notes.", nil)
                                                attributes:plain];
    }
    [[_notes textStorage] setAttributedString:shown];
    [_notes scrollRangeToVisible:NSMakeRange(0, 0)];
    [_panel orderFront:nil];
}

/// Only web and mail links are made, and those open in their programs
- (BOOL)textView:(NSTextView *)view clickedOnLink:(id)link atIndex:(NSUInteger)index
{
    NSURL *url = [link isKindOfClass:[NSURL class]] ? link : [NSURL URLWithString:[link description]];
    NSString *scheme = [[url scheme] lowercaseString];
    if ([scheme isEqual:@"http"] || [scheme isEqual:@"https"] || [scheme isEqual:@"mailto"]) {
        [[NSWorkspace sharedWorkspace] openURL:url];
    }
    return YES;
}

@end
