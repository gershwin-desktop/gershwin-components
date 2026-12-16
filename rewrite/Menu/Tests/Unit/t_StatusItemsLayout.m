/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The pure rules of the status items host (S11): the order kept by the
   autosave names, new items at the left, what folds when the bar is full,
   the one-time move of the old menu extras' keys and the session's own
   list, where a Command-dragged item lands and
   the slide.  Headless. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "MBStatusItemsLayout.h"
#include <math.h>

static NSString *const Clock = @"io.github.gershwin-desktop.statusitem.clock";
static NSString *const Battery = @"io.github.gershwin-desktop.statusitem.battery";
static NSString *const OldClock = @"io.github.gershwin-desktop.menuextra.clock";
static NSString *const OldBattery = @"io.github.gershwin-desktop.menuextra.battery";

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    START_SET("order")
    NSDictionary *added = nil;
    NSArray *order = MBStatusItemsOrder(@[ @"a", @"b", @"c" ], @{}, &added);
    PASS([order isEqual:(@[ @"c", @"b", @"a" ])], "with nothing saved the newest item is leftmost");
    PASS([added count] == 3, "and every item gets a place to save");
    order = MBStatusItemsOrder(@[ @"a", @"b", @"c" ], added, &added);
    PASS([order isEqual:(@[ @"c", @"b", @"a" ])] && [added count] == 0,
         "the saved places give the same order at the next start");
    order = MBStatusItemsOrder(@[ @"a", @"b", @"c" ], (@{@"a": @0, @"b": @2, @"c": @1}), &added);
    PASS([order isEqual:(@[ @"a", @"c", @"b" ])], "saved places decide the order");
    order = MBStatusItemsOrder(@[ @"a", @"new", @"b" ], (@{@"a": @0, @"b": @1}), &added);
    PASS([order isEqual:(@[ @"new", @"a", @"b" ])], "a new item goes to the left of the others");
    PASS([added[@"new"] integerValue] < 0 && [added count] == 1, "and only it gets a new place");
    order = MBStatusItemsOrder(@[ @"b", @"a" ], (@{@"a": @3, @"b": @3}), NULL);
    PASS([order isEqual:(@[ @"b", @"a" ])], "equal places keep the creation order");
    order = MBStatusItemsOrder(@[ @"b" ], (@{@"a": @0, @"b": @5}), NULL);
    PASS([order isEqual:(@[ @"b" ])], "places of items not there change nothing");
    END_SET("order")

    START_SET("overflow")
    NSArray *titles = @[ @100, @60, @60 ];
    NSArray *items = @[ @50, @40, @60 ];
    PASS(MBStatusItemsFoldCount(1000, 8, titles, items, 28) == 0, "everything fits: nothing folds");
    PASS(MBStatusItemsFoldCount(360, 8, titles, items, 28) == 1,
         "short of room the leftmost item folds first");
    PASS(MBStatusItemsFoldCount(330, 8, titles, items, 28) == 2, "then the next");
    PASS(MBStatusItemsFoldCount(200, 8, titles, items, 28) == 3,
         "the titles keep their room even when every item folds");
    PASS(MBStatusItemsFoldCount(200, 8, titles, @[], 28) == 0, "no items, nothing to fold");
    END_SET("overflow")

    START_SET("moving the old menu extras' keys")
    PASS([MBStatusItemNameForExtra(OldClock) isEqualToString:Clock],
         "an extra's identifier names its status item");
    NSDictionary *keys = MBStatusItemsMigratedKeys((@{@"GSMenuExtraOrder": @[ OldBattery, OldClock ],
                                                      @"GSMenuExtraEnabled": @[ OldClock ]}),
                                                   @[ Clock, Battery ]);
    PASS([keys[[@"StatusItem Position " stringByAppendingString:Battery]] integerValue] == 0
         && [keys[[@"StatusItem Position " stringByAppendingString:Clock]] integerValue] == 1,
         "the old order gives the places");
    PASS([keys[[@"StatusItem Visible " stringByAppendingString:Clock]] boolValue]
         && ![keys[[@"StatusItem Visible " stringByAppendingString:Battery]] boolValue],
         "the old enabled list gives the visibility");
    keys = MBStatusItemsMigratedKeys((@{@"GSMenuExtraEnabled": @[]}), @[ Clock, Battery ]);
    PASS([keys count] == 2 && ![keys[[@"StatusItem Visible " stringByAppendingString:Clock]] boolValue],
         "an empty enabled list hides every item (Q368)");
    keys = MBStatusItemsMigratedKeys((@{@"GSMenuExtraEnabled": @[ @"org.example.gone" ]}),
                                     @[ Clock ]);
    PASS([keys count] == 0, "a list that names no installed item is ignored (Q371)");
    keys = MBStatusItemsMigratedKeys((@{@"GSMenuExtraOrder": @[ OldClock ]}), @[ Clock ]);
    PASS([keys count] == 1, "a list never saved shows every item and writes no visibility");
    PASS([MBStatusItemsMigratedKeys(@{}, @[ Clock ]) count] == 0, "no old keys, nothing to move");
    END_SET("moving the old menu extras' keys")

    START_SET("the session's own list")
    PASS(MBStatusItemShownInSession(Clock, nil), "without a list every item shows");
    PASS(!MBStatusItemShownInSession(Clock, @[]), "an empty list shows none");
    PASS(MBStatusItemShownInSession(Clock, @[ OldClock ]), "the old identifiers name the items");
    PASS(MBStatusItemShownInSession([Clock stringByAppendingString:@" Item-2"], @[ OldClock ]),
         "a bundle's further items go with it");
    PASS(!MBStatusItemShownInSession(Battery, @[ OldClock ]), "other items stay off");
    END_SET("the session's own list")

    START_SET("Command-drag")
    PASS(MBStatusItemsDropSlot((@[ @10, @50, @90 ]), 5) == 0
         && MBStatusItemsDropSlot((@[ @10, @50, @90 ]), 60) == 2
         && MBStatusItemsDropSlot((@[ @10, @50, @90 ]), 200) == 3,
         "an item lands after every item whose middle it passed");
    PASS(!MBStatusItemsDraggedOff(-10, 22) && MBStatusItemsDraggedOff(-23, 22)
         && !MBStatusItemsDraggedOff(5, 22),
         "off the bar is more than a bar's thickness below it");
    NSArray *order = @[ @"a", @"h", @"b", @"c" ];
    PASS([MBStatusItemsMoved(order, @"c", @"a", @"b") isEqual:(@[ @"c", @"a", @"h", @"b" ])],
         "dropped before an item it stands there");
    PASS([MBStatusItemsMoved(order, @"a", nil, @"c") isEqual:(@[ @"h", @"b", @"c", @"a" ])],
         "dropped past the last it stands right of it");
    PASS([MBStatusItemsMoved(order, @"a", @"b", @"c") isEqual:(@[ @"h", @"a", @"b", @"c" ])],
         "hidden items keep their places among the others");
    PASS([MBStatusItemsMoved(order, @"a", nil, nil) isEqual:order], "alone on the bar nothing moves");
    NSArray *list = MBStatusItemsEnabledWithout(@[ OldClock, OldBattery ], @[ Clock, Battery ], Clock);
    PASS([list isEqual:(@[ OldBattery ])], "an item dragged off leaves the pane's enabled list");
    list = MBStatusItemsEnabledWithout(nil, @[ Clock, Battery ], Battery);
    PASS([list isEqual:(@[ OldClock ])], "a list never saved starts from the installed items");
    END_SET("Command-drag")

    START_SET("slide")
    PASS(MBStatusItemsSlideRemaining(0) == 1.0, "a slide starts where the item was");
    BOOL overshoot = NO;
    for (NSTimeInterval t = 0.0; t < MBStatusItemsSlideDuration; t += 0.01) {
        overshoot = overshoot || MBStatusItemsSlideRemaining(t) < -0.01;
    }
    PASS(overshoot, "overshoots its place once");
    PASS(fabs(MBStatusItemsSlideRemaining(MBStatusItemsSlideDuration - 0.01)) < 0.05
         && MBStatusItemsSlideRemaining(MBStatusItemsSlideDuration) == 0.0,
         "and is at rest after the duration (Q386)");
    END_SET("slide")

    [pool release];
    return 0;
}
