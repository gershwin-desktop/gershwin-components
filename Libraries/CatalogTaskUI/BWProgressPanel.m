/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BWProgressPanel.h"

/* Like the file manager's Go To, Run and Progress windows. */
static const CGFloat BWPanelScreenTopGap = 36.0;
/* Between the panels of two tasks: more than an accessory view adds. */
static const CGFloat BWPanelInterspace = 36.0;
static const CGFloat BWPanelRowLine = 1.0;
static const NSUInteger BWPanelVisibleRows = 4;

/* How high that many rows are, with the lines between them. */
static CGFloat heightOfRows(NSUInteger count)
{
    return count * ([BWProgressRow preferredSize].height + BWPanelRowLine) - BWPanelRowLine;
}

/* The ground the rows stand on. It is opaque, so that a text that changes
   leaves nothing of the one before. */
@interface BWProgressStack : NSView
@end

@implementation BWProgressStack

- (BOOL)isFlipped
{
    return YES;
}

- (BOOL)isOpaque
{
    return YES;
}

- (void)drawRect:(NSRect)rect
{
    [[NSColor windowBackgroundColor] set];
    NSRectFill(rect);
    [[NSColor gridColor] set];
    for (NSUInteger i = 1; i < [[self subviews] count]; i++) {
        NSRectFill(NSMakeRect(0, heightOfRows(i), NSWidth([self bounds]), BWPanelRowLine));
    }
}

@end

@implementation BWProgressPanel
{
    NSArray *_rows;
    NSScrollView *_scrollView;
    BWProgressStack *_stack;
    NSView *_accessoryView;
}

@synthesize rows = _rows;

- (instancetype)initWithRowDelegate:(id<BWProgressRowDelegate>)delegate autosaveName:(NSString *)name
{
    NSSize size = [BWProgressRow preferredSize];
    NSRect contentRect = NSMakeRect(0, 0, size.width, size.height);
    self = [super initWithContentRect:contentRect
                            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                      | NSWindowStyleMaskMiniaturizable
                              backing:NSBackingStoreBuffered
                                defer:NO];
    if (self) {
        [self setTitle:NSLocalizedString(@"Progress", @"Title of the progress window")];
        [self setReleasedWhenClosed:NO];
        [self setHidesOnDeactivate:NO];
        [self setFloatingPanel:NO];
        [self setBecomesKeyOnlyIfNeeded:YES];
        /* The ground of the rows, for what may come below them. */
        [self setBackgroundColor:[NSColor windowBackgroundColor]];

        _scrollView = [[NSScrollView alloc] initWithFrame:contentRect];
        [_scrollView setBorderType:NSNoBorder];
        [_scrollView setDrawsBackground:NO];
        _stack = [[BWProgressStack alloc] initWithFrame:contentRect];
        [_scrollView setDocumentView:_stack];
        [[self contentView] addSubview:_scrollView];

        BWProgressRow *row = [[[BWProgressRow alloc] initWithFrame:contentRect] autorelease];
        [row setDelegate:delegate];
        [self setRows:[NSArray arrayWithObject:row]];

        NSRect screen = [[NSScreen mainScreen] frame];
        [self setFrameTopLeftPoint:NSMakePoint(NSMinX(screen) + floor((NSWidth(screen) - size.width) / 2.0),
                                               NSMaxY(screen) - BWPanelScreenTopGap)];
        [self setFrameUsingName:name];
        /* The place below another panel is not one the user chose. */
        if (![self moveBelowOthers]) {
            [self setFrameAutosaveName:name];
        }
    }
    return self;
}

- (void)dealloc
{
    for (BWProgressRow *row in _rows) {
        [row setDelegate:nil];
    }
    [_rows release];
    [_stack release];
    [_scrollView release];
    [_accessoryView release];
    [super dealloc];
}

/* Makes the window as big as its rows and the view below them. The top edge
   stays where it is. */
- (void)layOut
{
    NSSize size = [BWProgressRow preferredSize];
    NSUInteger count = [_rows count];
    BOOL scrolls = count > BWPanelVisibleRows;
    CGFloat width = size.width + (scrolls ? [NSScroller scrollerWidth] : 0.0);
    CGFloat height = heightOfRows(scrolls ? BWPanelVisibleRows : count);
    CGFloat extra = _accessoryView != nil ? NSHeight([_accessoryView frame]) : 0.0;

    NSRect content = [self contentRectForFrameRect:[self frame]];
    content.origin.y = NSMaxY(content) - height - extra;
    content.size = NSMakeSize(width, height + extra);
    [self setFrame:[self frameRectForContentRect:content] display:NO];

    [_scrollView setHasVerticalScroller:scrolls];
    [_scrollView setFrame:NSMakeRect(0, extra, width, height)];
    [_stack setFrame:NSMakeRect(0, 0, size.width, heightOfRows(count))];
    for (NSUInteger i = 0; i < count; i++) {
        [[_rows objectAtIndex:i]
            setFrame:NSMakeRect(0, i * (size.height + BWPanelRowLine), size.width, size.height)];
    }
    [_accessoryView setFrame:NSMakeRect(0, 0, width, extra)];
    [[self contentView] setNeedsDisplay:YES];
}

- (BWProgressRow *)row
{
    return [_rows firstObject];
}

- (void)setRows:(NSArray *)rows
{
    for (BWProgressRow *row in _rows) {
        [row removeFromSuperview];
    }
    [_rows autorelease];
    _rows = [rows copy];
    for (BWProgressRow *row in _rows) {
        [_stack addSubview:row];
    }
    [self layOut];
}

/* YES when there were others in the way. */
- (BOOL)moveBelowOthers
{
    BOOL hasMoved = NO;
    BOOL isInTheWay = YES;
    while (isInTheWay) {
        isInTheWay = NO;
        for (NSWindow *other in [NSApp windows]) {
            if (other != self && [other isVisible] && [other isKindOfClass:[BWProgressPanel class]]
                && NSIntersectsRect([other frame], [self frame])) {
                CGFloat top = NSMinY([other frame]) - BWPanelInterspace;
                if (top - NSHeight([self frame]) < NSMinY([[NSScreen mainScreen] frame])) {
                    /* No room below, and overlapping beats a panel nobody sees. */
                    return YES;
                }
                [self setFrameTopLeftPoint:NSMakePoint(NSMinX([self frame]), top)];
                isInTheWay = YES;
                hasMoved = YES;
            }
        }
    }
    return hasMoved;
}

/* The place is kept as that of a window with one row, which is what a new
   one has: a kept frame says where the lower edge is, and this window grows
   downwards. */
- (NSString *)stringWithSavedFrame
{
    NSRect content = [self contentRectForFrameRect:[self frame]];
    NSSize size = [BWProgressRow preferredSize];
    content.origin.y = NSMaxY(content) - size.height;
    content.size = size;
    NSRect frame = [self frameRectForContentRect:content];
    NSMutableArray *numbers = [[[[super stringWithSavedFrame] componentsSeparatedByString:@" "] mutableCopy] autorelease];
    NSArray *place = [[NSString stringWithFormat:@"%d %d %d %d", (int)NSMinX(frame), (int)NSMinY(frame),
                                                 (int)NSWidth(frame), (int)NSHeight(frame)]
        componentsSeparatedByString:@" "];
    /* The screen follows the place. */
    [numbers replaceObjectsInRange:NSMakeRange(0, [place count]) withObjectsFromArray:place];
    return [numbers componentsJoinedByString:@" "];
}

/* A panel with a close button would take Escape for closing. With several
   tasks it is not clear which one is meant, so none is stopped. */
- (void)keyDown:(NSEvent *)event
{
    if ([_rows count] == 1 && [[event charactersIgnoringModifiers] isEqual:@"\e"]) {
        NSButton *stopButton = [[self row] stopButton];
        if (![stopButton isHidden]) {
            [stopButton performClick:self];
        }
    } else {
        [super keyDown:event];
    }
}

- (NSView *)accessoryView
{
    return _accessoryView;
}

- (void)setAccessoryView:(NSView *)view
{
    if (view == _accessoryView) {
        return;
    }
    [_accessoryView removeFromSuperview];
    [_accessoryView autorelease];
    _accessoryView = [view retain];
    if (view != nil) {
        [[self contentView] addSubview:view];
    }
    [self layOut];
}

@end
