/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBStatusItemsLayout.h"
#import "MenuBarLayout.h"

/* The library's key prefixes, spelled here as well so these rules stay
   free of AppKit; t_StatusItemsLayout checks that both agree. */
static NSString *const MBVisiblePrefix = @"StatusItem Visible ";
static NSString *const MBPositionPrefix = @"StatusItem Position ";

NSArray *MBStatusItemsOrder(NSArray *names, NSDictionary *saved, NSDictionary **newPlaces)
{
    NSInteger left = 0;
    BOOL any = NO;
    for (NSString *name in names) {
        NSNumber *place = saved[name];
        if (place != nil && (!any || [place integerValue] < left)) {
            left = [place integerValue];
            any = YES;
        }
    }
    NSMutableDictionary *places = [NSMutableDictionary dictionary];
    NSMutableDictionary *added = [NSMutableDictionary dictionary];
    for (NSString *name in names) {
        NSNumber *place = saved[name];
        if (place == nil) {
            left--;
            place = @(left);
            added[name] = place;
        }
        places[name] = place;
    }
    if (newPlaces != NULL) {
        *newPlaces = added;
    }
    /* Equal places (two items saved at one place by hand) keep their
       creation order. */
    return [names sortedArrayWithOptions:NSSortStable
                         usingComparator:^NSComparisonResult(id a, id b) {
        return [places[a] compare:places[b]];
    }];
}

NSUInteger MBStatusItemsFoldCount(CGFloat barWidth, CGFloat edgeMargin, NSArray *titleWidths,
                                  NSArray *itemWidths, CGFloat overflowWidth)
{
    NSUInteger visibleTitles = 0;
    NSUInteger folded = 0;
    [MenuBarLayout layoutForBarWidth:barWidth edgeMargin:edgeMargin titleWidths:titleWidths
                  titleOverflowWidth:overflowWidth extraWidths:itemWidths
                  extraOverflowWidth:overflowWidth visibleTitleCount:&visibleTitles
                 collapsedExtraCount:&folded];
    return folded;
}

NSString *MBStatusItemNameForExtra(NSString *extraIdentifier)
{
    return [extraIdentifier stringByReplacingOccurrencesOfString:@"menuextra"
                                                      withString:@"statusitem"];
}

NSDictionary *MBStatusItemsMigratedKeys(NSDictionary *oldDomain, NSArray *installed)
{
    NSMutableDictionary *keys = [NSMutableDictionary dictionary];
    id order = oldDomain[@"GSMenuExtraOrder"];
    if ([order isKindOfClass:[NSArray class]]) {
        NSInteger place = 0;
        for (id identifier in order) {
            if ([identifier isKindOfClass:[NSString class]]) {
                NSString *name = MBStatusItemNameForExtra(identifier);
                keys[[MBPositionPrefix stringByAppendingString:name]] = @(place);
                place++;
            }
        }
    }
    id enabled = oldDomain[@"GSMenuExtraEnabled"];
    if (![enabled isKindOfClass:[NSArray class]]) {
        /* Never saved: every item is shown, which needs no key. */
        return keys;
    }
    NSMutableSet *shown = [NSMutableSet set];
    for (id identifier in enabled) {
        if ([identifier isKindOfClass:[NSString class]]) {
            [shown addObject:MBStatusItemNameForExtra(identifier)];
        }
    }
    if ([shown count] > 0 && ![shown intersectsSet:[NSSet setWithArray:installed]]) {
        return keys;
    }
    for (NSString *name in installed) {
        keys[[MBVisiblePrefix stringByAppendingString:name]] = @([shown containsObject:name]);
    }
    return keys;
}

BOOL MBStatusItemShownInSession(NSString *name, NSArray *sessionList)
{
    if (![sessionList isKindOfClass:[NSArray class]]) {
        return YES;
    }
    NSRange item = [name rangeOfString:@" Item-"];
    NSString *bundle = item.location == NSNotFound ? name : [name substringToIndex:item.location];
    for (id identifier in sessionList) {
        if ([identifier isKindOfClass:[NSString class]]
            && [MBStatusItemNameForExtra(identifier) isEqualToString:bundle]) {
            return YES;
        }
    }
    return NO;
}
