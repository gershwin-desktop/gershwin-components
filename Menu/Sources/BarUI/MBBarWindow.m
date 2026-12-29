/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBBarWindow.h"
#import "MenuBarGeometry.h"
#import <GNUstepGUI/GSTheme.h>

/* Radius of the black rounded corners at the bar's top ends. */
static const CGFloat MBBarCornerRadius = 5.0;

NSString *const MBBarPressNotification = @"MBBarPressNotification";

@implementation MBBarWindow

/* A press on the screen's top row arrives just above the bar's views, where
   no hit test finds it; it is moved half a pixel inside (Q070). */
- (void)sendEvent:(NSEvent *)event
{
    NSEventType type = [event type];
    if (type == NSLeftMouseDown) {
        /* Before the press opens a menu and tracks it for as long as it
           is open: what changed on disk is shown first (Q444). */
        [[NSNotificationCenter defaultCenter] postNotificationName:MBBarPressNotification
                                                            object:self];
    }
    if (type == NSLeftMouseDown || type == NSRightMouseDown || type == NSOtherMouseDown) {
        NSPoint location = [event locationInWindow];
        NSPoint inside = MenuBarPointOffTopEdge(location, NSHeight([self frame]));
        if (!NSEqualPoints(inside, location)) {
            event = [NSEvent mouseEventWithType:type
                                       location:inside
                                  modifierFlags:[event modifierFlags]
                                      timestamp:[event timestamp]
                                   windowNumber:[event windowNumber]
                                        context:[event context]
                                    eventNumber:[event eventNumber]
                                     clickCount:[event clickCount]
                                       pressure:[event pressure]];
        }
    }
    [super sendEvent:event];
}

- (void)applicationDidChangeScreenParameters:(NSNotification *)notification
{
    (void)notification;
}

@end

@implementation MBBarView

- (void)drawRect:(NSRect)dirtyRect
{
    (void)dirtyRect;
    [[GSTheme theme] drawMenuRect:[self bounds] inView:self isHorizontal:YES itemCells:@[]];
}

/* The black rounded corners at the bar's top ends, drawn over the titles,
   so the screen's top corners look rounded whatever the bar shows. */
- (void)drawCorners
{
    NSRect bounds = [self bounds];
    CGFloat r = MBBarCornerRadius;
    CGFloat w = NSWidth(bounds);
    CGFloat h = NSHeight(bounds);
    NSBezierPath *corners = [NSBezierPath bezierPath];
    [corners moveToPoint:NSMakePoint(0, h)];
    [corners lineToPoint:NSMakePoint(r, h)];
    [corners appendBezierPathWithArcWithCenter:NSMakePoint(r, h - r)
                                        radius:r startAngle:90.0 endAngle:180.0 clockwise:NO];
    [corners closePath];
    [corners moveToPoint:NSMakePoint(w, h)];
    [corners lineToPoint:NSMakePoint(w - r, h)];
    [corners appendBezierPathWithArcWithCenter:NSMakePoint(w - r, h - r)
                                        radius:r startAngle:90.0 endAngle:0.0 clockwise:YES];
    [corners closePath];
    [[NSGraphicsContext currentContext] setShouldAntialias:YES];
    [[NSColor blackColor] setFill];
    [corners fill];
}

/* Every repaint starts here and covers the whole bar (Q095). */
- (BOOL)isOpaque
{
    return YES;
}

- (void)displayRectIgnoringOpacity:(NSRect)rect inContext:(NSGraphicsContext *)context
{
    (void)rect;
    [super displayRectIgnoringOpacity:[self bounds] inContext:context];
    if ([self window] != nil && [[self window] windowNumber] > 0) {
        [self lockFocus];
        [self drawCorners];
        [self unlockFocus];
    }
}

- (void)displayIfNeededInRectIgnoringOpacity:(NSRect)rect
{
    (void)rect;
    if ([self needsDisplay]) {
        [self displayRectIgnoringOpacity:[self bounds] inContext:nil];
    }
}

@end
