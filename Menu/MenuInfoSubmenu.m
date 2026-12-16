/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MenuInfoSubmenu.h"
#import "MenuQuitPolicy.h"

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

static BOOL BelongsInApplicationMenu(NSMenuItem *item)
{
    if (![item hasSubmenu]) {
        return YES;
    }
    NSString *title = [item title];
    return [title isEqualToString:@"Info"] || [title isEqualToString:@"Services"];
}

BOOL MenuGatherApplicationMenu(NSMenu *bar, NSString *name)
{
    if (bar == nil || [name length] == 0) {
        return NO;
    }
    NSMenuItem *appItem = nil;
    NSMutableArray *moving = [NSMutableArray array];
    for (NSMenuItem *item in [bar itemArray]) {
        if (appItem == nil && [item hasSubmenu] && [[item title] isEqualToString:name]) {
            appItem = item;
        } else if (BelongsInApplicationMenu(item)) {
            [moving addObject:item];
        }
    }
    /* Separators between gathered items mean nothing once they are gone. */
    NSMutableArray *kept = [NSMutableArray array];
    for (NSMenuItem *item in moving) {
        if (![item isSeparatorItem]) {
            [kept addObject:item];
        }
    }
    if ([kept count] == 0) {
        return NO;
    }

    for (NSMenuItem *item in moving) {
        [bar removeItem:item];
    }
    NSMenu *appMenu;
    if (appItem != nil) {
        appMenu = [appItem submenu];
        if ([bar indexOfItem:appItem] != 0) {
            [bar removeItem:appItem];
            [bar insertItem:appItem atIndex:0];
        }
    } else {
        appItem = [[NSMenuItem alloc] initWithTitle:name action:NULL keyEquivalent:@""];
        appMenu = [[NSMenu alloc] initWithTitle:name];
        [appMenu setAutoenablesItems:[bar autoenablesItems]];
        [appItem setSubmenu:appMenu];
        [bar insertItem:appItem atIndex:0];
    }
    for (NSMenuItem *item in kept) {
        [appMenu addItem:item];
    }
    return YES;
}

static BOOL MenuHoldsQuit(NSMenu *menu)
{
    for (NSMenuItem *item in [menu itemArray]) {
        if (![item hasSubmenu] && MenuQuitItemIsQuit(item)) {
            return YES;
        }
    }
    return NO;
}

BOOL MenuMoveQuitToApplicationMenu(NSMenu *bar, NSString *name)
{
    if (bar == nil || [name length] == 0 || [bar numberOfItems] == 0) {
        return NO;
    }
    NSMenuItem *first = [bar itemAtIndex:0];
    BOOL haveAppMenu = [first hasSubmenu] && [[first title] isEqualToString:name];
    if (haveAppMenu && MenuHoldsQuit([first submenu])) {
        return NO;
    }
    /* Only the program's first own menu: a Quit deeper in the bar is not
       the program's Quit command. */
    NSInteger fileIndex = haveAppMenu ? 1 : 0;
    if (fileIndex >= [bar numberOfItems] || ![[bar itemAtIndex:fileIndex] hasSubmenu]) {
        return NO;
    }
    NSArray *taken = MenuQuitTakeQuitFromMenu([[bar itemAtIndex:fileIndex] submenu]);
    if ([taken count] == 0) {
        return NO;
    }
    NSMenuItem *quit = [[taken objectAtIndex:0] objectForKey:@"item"];

    NSMenu *appMenu;
    if (haveAppMenu) {
        appMenu = [first submenu];
    } else {
        NSMenuItem *appItem = [[NSMenuItem alloc] initWithTitle:name action:NULL keyEquivalent:@""];
        appMenu = [[NSMenu alloc] initWithTitle:name];
        [appMenu setAutoenablesItems:[bar autoenablesItems]];
        [appItem setSubmenu:appMenu];
        [bar insertItem:appItem atIndex:0];
    }
    if ([appMenu numberOfItems] > 0 && ![[[appMenu itemArray] lastObject] isSeparatorItem]) {
        [appMenu addItem:[NSMenuItem separatorItem]];
    }
    [appMenu addItem:quit];
    return YES;
}
