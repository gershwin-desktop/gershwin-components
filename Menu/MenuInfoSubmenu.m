/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuInfoSubmenu.h"

static NSString *TrimmedLabel(NSString *label)
{
    NSString *trimmed = [label stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    /* Both the three dots and the ellipsis character end such labels. */
    while ([trimmed hasSuffix:@"."] || [trimmed hasSuffix:@"…"]) {
        trimmed = [trimmed substringToIndex:[trimmed length] - 1];
    }
    return trimmed;
}

BOOL MenuInfoLabelOpensInfoPanel(NSString *label)
{
    if (![label isKindOfClass:[NSString class]]) {
        return NO;
    }
    NSString *trimmed = TrimmedLabel(label);
    for (NSString *name in @[@"Info Panel", @"Info", @"About"]) {
        if ([trimmed caseInsensitiveCompare:name] == NSOrderedSame) {
            return YES;
        }
    }
    return NO;
}

static NSInteger IndexOfInfoSubmenu(NSMenu *menu)
{
    NSArray *items = [menu itemArray];
    for (NSUInteger i = 0; i < [items count]; i++) {
        NSMenuItem *item = [items objectAtIndex:i];
        if ([item hasSubmenu] && [[item title] isEqualToString:@"Info"]) {
            return (NSInteger)i;
        }
    }
    return -1;
}

BOOL MenuInlineInfoSubmenu(NSMenu *applicationMenu, NSString *name)
{
    if (applicationMenu == nil) {
        return NO;
    }
    NSInteger infoIndex = IndexOfInfoSubmenu(applicationMenu);
    if (infoIndex < 0) {
        return NO;
    }

    NSMenuItem *infoItem = [applicationMenu itemAtIndex:infoIndex];
    NSMenu *infoMenu = [infoItem submenu];
    NSArray *moved = [[infoMenu itemArray] copy];
    /* Each item belongs to one menu: taken out of Info before it moves. */
    while ([infoMenu numberOfItems] > 0) {
        [infoMenu removeItemAtIndex:0];
    }
    [applicationMenu removeItemAtIndex:infoIndex];

    NSInteger at = infoIndex;
    BOOL lastWasSeparator = (at == 0) || [[applicationMenu itemAtIndex:at - 1] isSeparatorItem];
    BOOL renamed = NO;
    BOOL separatorDue = !lastWasSeparator;
    for (NSMenuItem *item in moved) {
        if ([item isSeparatorItem]) {
            if (!lastWasSeparator) {
                separatorDue = YES;
            }
            continue;
        }
        if (separatorDue) {
            [applicationMenu insertItem:[NSMenuItem separatorItem] atIndex:at++];
            separatorDue = NO;
        }
        [applicationMenu insertItem:item atIndex:at++];
        lastWasSeparator = NO;
        if (!renamed && [name length] > 0 && MenuInfoLabelOpensInfoPanel([item title])) {
            [item setTitle:[NSString stringWithFormat:@"About %@", name]];
            renamed = YES;
            /* About stands alone at the top, as in every program. */
            separatorDue = YES;
        }
    }
    /* The program's own entries stand apart from Services, Hide and Quit. */
    if (!lastWasSeparator && at < [applicationMenu numberOfItems]
        && ![[applicationMenu itemAtIndex:at] isSeparatorItem]) {
        [applicationMenu insertItem:[NSMenuItem separatorItem] atIndex:at];
    }
    return YES;
}
