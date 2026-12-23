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

@implementation BWProgressPanel
{
    BWProgressRow *_row;
    NSView *_accessoryView;
}

@synthesize row = _row;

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
        /* As the row, for what may come below it. */
        [self setBackgroundColor:[NSColor controlBackgroundColor]];

        _row = [[BWProgressRow alloc] initWithFrame:contentRect];
        [_row setDelegate:delegate];
        [[self contentView] addSubview:_row];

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
    [_row setDelegate:nil];
    [_row release];
    [_accessoryView release];
    [super dealloc];
}

/* The top edge stays where it is. */
- (void)setContentHeight:(CGFloat)height
{
    NSPoint topLeft = NSMakePoint(NSMinX([self frame]), NSMaxY([self frame]));
    [self setContentSize:NSMakeSize([BWProgressRow preferredSize].width, height)];
    [self setFrameTopLeftPoint:topLeft];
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

/* A frame is kept by its lower edge, which is the right one only without
   the accessory view; taking the view away saves the frame again. */
- (void)saveFrameUsingName:(NSString *)name
{
    if (_accessoryView == nil) {
        [super saveFrameUsingName:name];
    }
}

/* A panel with a close button would take Escape for closing. */
- (void)keyDown:(NSEvent *)event
{
    if ([[event charactersIgnoringModifiers] isEqual:@"\e"]) {
        [[_row stopButton] performClick:self];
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

    NSSize size = [BWProgressRow preferredSize];
    CGFloat extra = view != nil ? NSHeight([view frame]) : 0.0;
    [self setContentHeight:size.height + extra];
    [_row setFrame:NSMakeRect(0, extra, size.width, size.height)];
    if (view != nil) {
        [view setFrame:NSMakeRect(0, 0, size.width, extra)];
        [[self contentView] addSubview:view];
    }
    [[self contentView] setNeedsDisplay:YES];
}

@end
