/* t_NotificationStackLayout.m - the column of notification panels never
 * overlaps and leaves no gap at rest, the easing runs from 0 to 1, and a
 * panel's window frame, in device pixels, keeps the margins and the column
 * at every scale factor.  Headless.
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "NotificationStackLayout.h"

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    NSArray *heights = @[ @60, @80, @60 ];

    PASS_EQUAL([GWNotificationStackLayout restingTopsForHeights:heights gap:10],
               (@[ @0, @70, @160 ]), "at rest each panel is one gap below the one above");
    PASS_EQUAL([GWNotificationStackLayout restingTopsForHeights:@[] gap:10], @[], "an empty column is empty");

    /* The lower panel is still far above where it will end up, the upper one
       is not: left alone they would overlap. */
    NSArray *tops = @[ @50, @20, @160 ];
    NSArray *sep = [GWNotificationStackLayout separatedTopsForTops:tops heights:heights gap:10];
    BOOL clear = YES;
    for (NSUInteger i = 1; i < [sep count]; i++) {
        CGFloat above = [[sep objectAtIndex:i - 1] doubleValue] + [[heights objectAtIndex:i - 1] doubleValue];
        clear = clear && [[sep objectAtIndex:i] doubleValue] >= above + 10 - 0.0001;
    }
    PASS(clear, "separated panels keep at least the gap between them");
    PASS_EQUAL([sep objectAtIndex:0], @50, "the topmost panel is where it was");
    PASS_EQUAL([GWNotificationStackLayout separatedTopsForTops:(@[ @0, @70, @160 ]) heights:heights gap:10],
               (@[ @0, @70, @160 ]), "a column at rest is left as it is");

    PASS([GWNotificationStackLayout easeOut:0] == 0 && [GWNotificationStackLayout easeOut:1] == 1, "easeOut spans 0 to 1");
    PASS([GWNotificationStackLayout easeIn:0] == 0 && [GWNotificationStackLayout easeIn:1] == 1, "easeIn spans 0 to 1");
    PASS([GWNotificationStackLayout easeOut:0.5] > 0.5, "easeOut is ahead of linear at the middle");
    PASS([GWNotificationStackLayout easeIn:0.5] < 0.5, "easeIn is behind linear at the middle");
    PASS([GWNotificationStackLayout easeOut:-1] == 0 && [GWNotificationStackLayout easeOut:2] == 1, "progress is clamped");

    /* A screen of 1920 x 1080 pixels whose menu bar takes the top 33 pixels
       (22 points at 1.5).  Window frames are device pixels; the column, the
       margins and the slide are in points. */
    NSRect area = NSMakeRect(0, 0, 1920, 1047);
    NSRect f1 = [GWNotificationStackLayout panelFrameInArea:area panelSize:NSMakeSize(320, 80)
                                                        top:0 offset:0 margin:12 scale:1.0];
    PASS(NSEqualRects(f1, NSMakeRect(1920 - 12 - 320, 1047 - 12 - 80, 320, 80)),
         "at 1 the panel is one margin in from the right and below the menu bar");
    NSRect f15 = [GWNotificationStackLayout panelFrameInArea:area panelSize:NSMakeSize(480, 120)
                                                         top:0 offset:0 margin:12 scale:1.5];
    PASS(NSEqualRects(f15, NSMakeRect(1920 - 18 - 480, 1047 - 18 - 120, 480, 120)),
         "at 1.5 the whole panel is on the screen and the margins grow with the scale");
    NSRect second = [GWNotificationStackLayout panelFrameInArea:area panelSize:NSMakeSize(480, 120)
                                                            top:94 offset:0 margin:12 scale:1.5];
    PASS(NSMaxY(second) <= NSMinY(f15) - 14 * 1.5 + 0.0001,
         "at 1.5 the panel 80 points and a 14 point gap lower does not overlap the one above");
    NSRect f2 = [GWNotificationStackLayout panelFrameInArea:area panelSize:NSMakeSize(640, 160)
                                                        top:0 offset:332 margin:12 scale:2.0];
    PASS(NSMinX(f2) >= NSMaxX(area), "at 2 a panel pushed out by its width and margin is off the screen");
    NSRect odd = [GWNotificationStackLayout panelFrameInArea:area panelSize:NSMakeSize(400, 100)
                                                         top:10.3 offset:3.3 margin:12 scale:1.25];
    PASS(odd.origin.x == floor(odd.origin.x) && odd.origin.y == floor(odd.origin.y),
         "the frame is on whole pixels at a fractional scale");

    [arp release];
    return 0;
}
