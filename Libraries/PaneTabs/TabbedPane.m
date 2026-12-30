/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "TabbedPane.h"

/* From AppearanceMetrics.h */
static const CGFloat kSideMargin = 24.0;   /* inset tab panes to window edge */
static const CGFloat kTopMargin = 12.0;    /* tab control to window top */
static const CGFloat kBottomMargin = 20.0;

/* The area System Preferences gives every pane. */
static const CGFloat kPaneWidth = 640.0;
static const CGFloat kPaneHeight = 440.0;

/* The view of a tab. NSTabView and autoresizing size views with setFrame:,
   which does not pass through setFrameSize:, where the content lays itself
   out; so the content's size is set from here. */
@interface PaneTabContainerView : NSView
@end

@implementation PaneTabContainerView

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
    (void)oldSize;
    for (NSView *view in [self subviews]) {
        [view setFrameSize:[self bounds].size];
    }
}

@end

@implementation TabbedPane

- (void)dealloc
{
    [_tabView setDelegate:nil];
    [_shownTab tabDidHide];
    [_tabView release];
    [super dealloc];
}

- (NSArray *)tabClasses
{
    return [NSArray array];
}

#pragma mark - Views

/* What a tab shows that this computer cannot use. */
- (NSView *)viewWithReason:(NSString *)reason size:(NSSize)size
{
    NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)] autorelease];
    NSFont *font = [NSFont systemFontOfSize:13];
    /* Room for a few lines: the text wraps, and is longer in some languages. */
    const CGFloat height = 5 * ceil([font defaultLineHeightForFont]);
    NSTextField *label = [[[NSTextField alloc] initWithFrame:
        NSMakeRect(kSideMargin, floor((size.height - height) / 2),
                   size.width - 2 * kSideMargin, height)] autorelease];
    [[label cell] setWraps:YES];
    [label setFont:font];
    [label setAlignment:NSCenterTextAlignment];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setStringValue:reason];
    [label setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin | NSViewMaxYMargin];
    [view addSubview:label];
    return view;
}

- (void)addTabOfClass:(Class<PaneTab>)tabClass
{
    id<PaneTab> tab = nil;
    NSRect frame = [_tabView contentRect];
    NSView *content;

    if ([tabClass isCompatible]) {
        tab = [[[(Class)tabClass alloc] init] autorelease];
        content = [tab createMainView];
    } else {
        content = [self viewWithReason:[tabClass compatibilityReason] size:frame.size];
    }

    NSView *container = [[[PaneTabContainerView alloc] initWithFrame:frame] autorelease];
    [content setFrameOrigin:NSZeroPoint];
    [content setFrameSize:frame.size];
    [container addSubview:content];

    /* The identifier keeps the tab object with its item. */
    NSTabViewItem *item = [[[NSTabViewItem alloc] initWithIdentifier:tab] autorelease];
    [item setLabel:[tabClass tabTitle]];
    [item setView:container];
    [_tabView addTabViewItem:item];
}

- (NSView *)loadMainView
{
    if (_mainView == nil) {
        _mainView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, kPaneWidth, kPaneHeight)];
        [_mainView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

        _tabView = [[NSTabView alloc] initWithFrame:
            NSMakeRect(kSideMargin, kBottomMargin, kPaneWidth - 2 * kSideMargin,
                       kPaneHeight - kTopMargin - kBottomMargin)];
        [_tabView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [_mainView addSubview:_tabView];
        for (Class tabClass in [self tabClasses]) {
            [self addTabOfClass:tabClass];
        }
        [_tabView setDelegate:self];
    }
    return _mainView;
}

- (NSString *)mainNibName
{
    return nil;
}

#pragma mark - The tab in view

- (void)showTab:(id<PaneTab>)tab
{
    if (tab == _shownTab) {
        return;
    }
    [_shownTab tabDidHide];
    _shownTab = tab;
    [_shownTab tabDidShow];
}

- (void)didSelect
{
    [super didSelect];
    _paneIsSelected = YES;
    [self showTab:[[_tabView selectedTabViewItem] identifier]];
}

- (void)didUnselect
{
    [super didUnselect];
    _paneIsSelected = NO;
    [self showTab:nil];
}

- (void)tabView:(NSTabView *)tabView didSelectTabViewItem:(NSTabViewItem *)item
{
    (void)tabView;
    if (_paneIsSelected) {
        [self showTab:[item identifier]];
    }
}

@end
