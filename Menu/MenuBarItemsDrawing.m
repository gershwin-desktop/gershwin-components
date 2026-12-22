/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuBarItemsDrawing.h"

void MenuBarDrawItems(NSMenuView *view, NSRect dirtyRect)
{
    /* Sized first, as the theme's drawing is: the items' places come from
       the sizing, and an item added since has no place before it. */
    if ([view needsSizing]) {
        [view sizeToFit];
    }
    NSInteger count = [[view menu] numberOfItems];
    for (NSInteger i = 0; i < count; i++) {
        NSMenuItemCell *cell = [view menuItemCellForItemAtIndex:i];
        if (cell == nil) {
            continue;
        }
        NSRect rect = [view rectOfItemAtIndex:i];
        if (NSIntersectsRect(dirtyRect, rect)) {
            [cell drawWithFrame:rect inView:view];
        }
    }
}
