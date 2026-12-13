/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "StickyInfoPanel.h"
#import "StickyNoteController.h"
#import "StickyNoteView.h"
#import "StickyNoteColors.h"

/* Window margins and spacing from the appearance metrics. */
static const CGFloat kTopMargin = 15.0;
static const CGFloat kSideMargin = 24.0;
static const CGFloat kBottomMargin = 20.0;
static const CGFloat kLabelGap = 8.0;
static const CGFloat kRowGap = 8.0;
static const CGFloat kRowHeight = 17.0;
static const CGFloat kLabelWidth = 80.0;
static const CGFloat kValueWidth = 170.0;

static NSTextField *InfoLabel(NSString *text, NSTextAlignment alignment)
{
    NSTextField *label = [[[NSTextField alloc] initWithFrame:NSZeroRect] autorelease];
    [label setStringValue:text];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setAlignment:alignment];
    [label setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
    return label;
}

@implementation StickyInfoPanel

+ (StickyInfoPanel *)sharedPanel
{
    static StickyInfoPanel *shared = nil;
    if (shared == nil) {
        shared = [[StickyInfoPanel alloc] init];
    }
    return shared;
}

- (id)init
{
    self = [super init];
    if (self == nil) {
        return nil;
    }
    NSArray *titles = [NSArray arrayWithObjects:
        NSLocalizedString(@"Created:", nil), NSLocalizedString(@"Modified:", nil), NSLocalizedString(@"Color:", nil), NSLocalizedString(@"Characters:", nil), nil];
    NSUInteger rows = [titles count];
    CGFloat width = kSideMargin + kLabelWidth + kLabelGap + kValueWidth + kSideMargin;
    CGFloat height = kTopMargin + rows * kRowHeight + (rows - 1) * kRowGap + kBottomMargin;

    panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                       styleMask:NSTitledWindowMask | NSClosableWindowMask
                                                 | NSUtilityWindowMask
                                         backing:NSBackingStoreBuffered
                                           defer:YES];
    [panel setTitle:NSLocalizedString(@"Note Info", nil)];
    [panel setFloatingPanel:YES];
    /* The note keeps the keyboard, so typing and the Note menu still go
     * to it while the panel is open. */
    [panel setBecomesKeyOnlyIfNeeded:YES];
    [panel setHidesOnDeactivate:YES];
    [panel setReleasedWhenClosed:NO];

    NSView *content = [panel contentView];
    NSMutableArray *values = [NSMutableArray array];
    CGFloat y = height - kTopMargin - kRowHeight;
    for (NSString *title in titles) {
        NSTextField *label = InfoLabel(title, NSRightTextAlignment);
        [label setFrame:NSMakeRect(kSideMargin, y, kLabelWidth, kRowHeight)];
        [content addSubview:label];
        NSTextField *value = InfoLabel(@"", NSLeftTextAlignment);
        [value setFrame:NSMakeRect(kSideMargin + kLabelWidth + kLabelGap, y,
                                   kValueWidth, kRowHeight)];
        [content addSubview:value];
        [values addObject:value];
        y -= kRowHeight + kRowGap;
    }
    createdValue = [[values objectAtIndex:0] retain];
    modifiedValue = [[values objectAtIndex:1] retain];
    colorValue = [[values objectAtIndex:2] retain];
    lengthValue = [[values objectAtIndex:3] retain];

    formatter = [[NSDateFormatter alloc] init];
    [formatter setDateStyle:NSDateFormatterMediumStyle];
    [formatter setTimeStyle:NSDateFormatterShortStyle];

    if (![panel setFrameUsingName:@"StickiesNoteInfo"]) {
        [panel center];
    }
    [panel setFrameAutosaveName:@"StickiesNoteInfo"];
    return self;
}

- (void)dealloc
{
    [panel release];
    [createdValue release];
    [modifiedValue release];
    [colorValue release];
    [lengthValue release];
    [formatter release];
    [super dealloc];
}

- (void)refresh
{
    if (note == nil) {
        return;
    }
    [createdValue setStringValue:[formatter stringFromDate:[note creationDate]] ?: @""];
    [modifiedValue setStringValue:[formatter stringFromDate:[note modificationDate]] ?: @""];
    /* The color name doubles as the saved value, which is lowercase. */
    [colorValue setStringValue:
        [[StickyNoteColors nameForColor:[note noteColor]] capitalizedString]];
    [lengthValue setStringValue:[NSString stringWithFormat:@"%lu",
        (unsigned long)[[[[note noteView] textView] string] length]]];
}

- (void)showForNote:(StickyNoteController *)aNote
{
    note = aNote;
    [self refresh];
    [panel orderFront:nil];
}

- (void)noteDidChange:(StickyNoteController *)aNote
{
    if (![panel isVisible]) {
        return;
    }
    note = aNote;
    [self refresh];
}

- (void)noteWillClose:(StickyNoteController *)aNote
{
    if (note == aNote) {
        note = nil;
        [panel orderOut:nil];
    }
}

@end
