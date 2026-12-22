/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLEpisodeNotesPanel.h"
#import "SLFormat.h"
#import "PodcastEpisode.h"
#import "PodcastShowNotes.h"

static const CGFloat kWidth = 440;
static const CGFloat kHeight = 420;
static const CGFloat kMargin = 14;
static const CGFloat kLineHeight = 18;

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
        [_panel setMinSize:NSMakeSize(300, 220)];
        [_panel setFrameAutosaveName:@"SoundLibraryEpisodeInfo"];
        NSView *content = [_panel contentView];
        CGFloat width = kWidth - 2 * kMargin;
        CGFloat y = kHeight - kMargin - kLineHeight;
        _title = [self labelWithFont:[NSFont boldSystemFontOfSize:13] frame:NSMakeRect(kMargin, y, width, kLineHeight)];
        y -= kLineHeight;
        _show = [self labelWithFont:[NSFont systemFontOfSize:12] frame:NSMakeRect(kMargin, y, width, kLineHeight)];
        [_show setTextColor:[NSColor darkGrayColor]];
        y -= kLineHeight;
        _info = [self labelWithFont:[NSFont systemFontOfSize:11] frame:NSMakeRect(kMargin, y, width, kLineHeight)];
        [_info setTextColor:[NSColor darkGrayColor]];
        y -= 8;
        [content addSubview:_title];
        [content addSubview:_show];
        [content addSubview:_info];

        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(kMargin, kMargin, width, y - kMargin)];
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
    PodcastShowNotes *notes = [PodcastShowNotes notesWithHTML:html];
    NSString *text = [[notes text] length] > 0 ? [notes text]
        : (episode ? NSLocalizedString(@"This episode has no notes.", nil) : @"");
    NSDictionary *plain = @{NSFontAttributeName: [NSFont systemFontOfSize:12],
                            NSForegroundColorAttributeName: [NSColor blackColor]};
    NSMutableAttributedString *shown = [[NSMutableAttributedString alloc] initWithString:text attributes:plain];
    for (PodcastNoteLink *link in [notes links]) {
        NSURL *url = [NSURL URLWithString:[link URL]];
        if (url == nil || NSMaxRange([link range]) > [shown length]) {
            continue;
        }
        [shown addAttributes:@{NSLinkAttributeName: url,
                               NSForegroundColorAttributeName: [NSColor blueColor],
                               NSUnderlineStyleAttributeName: @(NSUnderlineStyleSingle)}
                       range:[link range]];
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
