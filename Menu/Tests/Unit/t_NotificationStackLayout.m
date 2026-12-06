/* t_NotificationStackLayout.m - the column of notification panels never
 * overlaps and leaves no gap at rest, and the easing runs from 0 to 1.
 * Headless.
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

    [arp release];
    return 0;
}
