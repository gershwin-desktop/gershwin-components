/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBNormalizeMenu.h"
#import "MBMenuNode.h"
#import "MenuQuitPolicy.h"
#import <AppKit/NSEvent.h>

/* The rules of the old Menu's MenuInfoSubmenu (tested there by
   t_MenuInfoSubmenu, ported case by case into t_NormalizeMenu), on values
   instead of NSMenus, so the source's tree is never changed. */

static NSString *TrimmedLabel(NSString *label)
{
    NSString *trimmed = [label stringByTrimmingCharactersInSet:
                                   [NSCharacterSet whitespaceCharacterSet]];
    /* Both the three dots and the ellipsis character end such labels. */
    while ([trimmed hasSuffix:@"."] || [trimmed hasSuffix:@"\u2026"]) {
        trimmed = [trimmed substringToIndex:[trimmed length] - 1];
    }
    return trimmed;
}

BOOL MBLabelOpensInfoPanel(NSString *label)
{
    if (![label isKindOfClass:[NSString class]]) {
        return NO;
    }
    NSString *trimmed = TrimmedLabel(label);
    for (NSString *name in @[ @"Info Panel", @"Info", @"About" ]) {
        if ([trimmed caseInsensitiveCompare:name] == NSOrderedSame) {
            return YES;
        }
    }
    return NO;
}

BOOL MBNodeIsQuit(MBMenuNode *node)
{
    if ([node isSeparator] || node.children != nil) {
        return NO;
    }
    if (MenuQuitLabelMeansQuit(node.title)) {
        return YES;
    }
    NSUInteger mods = node.modifiers;
    return [node.keyEquivalent isEqualToString:@"q"]
        && (mods & (NSCommandKeyMask | NSControlKeyMask)) != 0
        && (mods & NSShiftKeyMask) == 0;
}

/* A new application menu named name, as the old Menu makes one. */
static MBMenuNode *ApplicationMenu(NSString *name, NSArray *children)
{
    return [MBMenuNode submenuWithTitle:name role:MBMenuRoleSubmenu children:children token:nil];
}

static BOOL BelongsInApplicationMenu(MBMenuNode *item)
{
    if (item.children == nil) {
        return YES;
    }
    return [item.title isEqualToString:@"Info"] || [item.title isEqualToString:@"Services"];
}

MBMenuNode *MBGatherApplicationMenu(MBMenuNode *root, NSString *name)
{
    if (root == nil || [name length] == 0) {
        return root;
    }
    MBMenuNode *appItem = nil;
    NSMutableArray *staying = [NSMutableArray array];
    NSMutableArray *kept = [NSMutableArray array];
    for (MBMenuNode *item in root.children) {
        if (appItem == nil && item.children != nil && [item.title isEqualToString:name]) {
            appItem = item;
        } else if (BelongsInApplicationMenu(item)) {
            /* Separators between gathered items mean nothing once they are
               gone. */
            if (![item isSeparator]) {
                [kept addObject:item];
            }
        } else {
            [staying addObject:item];
        }
    }
    if ([kept count] == 0) {
        return root;
    }
    appItem = appItem != nil
        ? [appItem nodeWithChildren:[appItem.children arrayByAddingObjectsFromArray:kept]]
        : ApplicationMenu(name, kept);
    [staying insertObject:appItem atIndex:0];
    return [root nodeWithChildren:staying];
}

MBMenuNode *MBMoveQuitToApplicationMenu(MBMenuNode *root, NSString *name)
{
    NSMutableArray *bar = [root.children mutableCopy];
    if (root == nil || [name length] == 0 || [bar count] == 0) {
        return root;
    }
    MBMenuNode *first = bar[0];
    BOOL haveAppMenu = first.children != nil && [first.title isEqualToString:name];
    if (haveAppMenu) {
        for (MBMenuNode *item in first.children) {
            if (MBNodeIsQuit(item)) {
                return root;
            }
        }
    }
    /* Only the program's first own menu: a Quit deeper in the bar is not
       the program's Quit command. */
    NSUInteger fileIndex = haveAppMenu ? 1 : 0;
    if (fileIndex >= [bar count] || [bar[fileIndex] children] == nil) {
        return root;
    }
    NSMutableArray *file = [[bar[fileIndex] children] mutableCopy];
    NSUInteger quitIndex = [file indexOfObjectPassingTest:^BOOL(MBMenuNode *item, NSUInteger i,
                                                                BOOL *stop) {
        (void)i;
        (void)stop;
        return MBNodeIsQuit(item);
    }];
    if (quitIndex == NSNotFound) {
        return root;
    }
    MBMenuNode *quit = file[quitIndex];
    [file removeObjectAtIndex:quitIndex];
    /* A separator before Quit kept apart the items above it from Quit. */
    if (quitIndex > 0 && [file[quitIndex - 1] isSeparator]
        && (quitIndex == [file count] || [file[quitIndex] isSeparator])) {
        [file removeObjectAtIndex:quitIndex - 1];
    }
    bar[fileIndex] = [bar[fileIndex] nodeWithChildren:file];

    NSMutableArray *appItems = haveAppMenu ? [first.children mutableCopy] : [NSMutableArray array];
    if ([appItems count] > 0 && ![[appItems lastObject] isSeparator]) {
        [appItems addObject:[MBMenuNode separator]];
    }
    [appItems addObject:quit];
    if (haveAppMenu) {
        bar[0] = [first nodeWithChildren:appItems];
    } else {
        [bar insertObject:ApplicationMenu(name, appItems) atIndex:0];
    }
    return [root nodeWithChildren:bar];
}

MBMenuNode *MBInlineInfoSubmenu(MBMenuNode *applicationMenu, NSString *name)
{
    NSMutableArray *items = [applicationMenu.children mutableCopy];
    NSUInteger infoIndex = [items indexOfObjectPassingTest:^BOOL(MBMenuNode *item, NSUInteger i,
                                                                 BOOL *stop) {
        (void)i;
        (void)stop;
        return item.children != nil && [item.title isEqualToString:@"Info"];
    }];
    if (applicationMenu == nil || infoIndex == NSNotFound) {
        return applicationMenu;
    }
    NSArray *moved = [items[infoIndex] children];
    [items removeObjectAtIndex:infoIndex];

    NSUInteger at = infoIndex;
    BOOL lastWasSeparator = at == 0 || [items[at - 1] isSeparator];
    BOOL renamed = NO;
    BOOL separatorDue = !lastWasSeparator;
    for (MBMenuNode *original in moved) {
        MBMenuNode *item = original;
        if ([item isSeparator]) {
            if (!lastWasSeparator) {
                separatorDue = YES;
            }
            continue;
        }
        if (separatorDue) {
            [items insertObject:[MBMenuNode separator] atIndex:at++];
            separatorDue = NO;
        }
        if (!renamed && [name length] > 0 && MBLabelOpensInfoPanel(item.title)) {
            item = [item nodeWithTitle:[NSString stringWithFormat:@"About %@", name]];
            renamed = YES;
            /* About stands alone at the top, as in every program. */
            separatorDue = YES;
        }
        [items insertObject:item atIndex:at++];
        lastWasSeparator = NO;
    }
    /* The program's own entries stand apart from Services, Hide and Quit. */
    if (!lastWasSeparator && at < [items count] && ![items[at] isSeparator]) {
        [items insertObject:[MBMenuNode separator] atIndex:at];
    }
    return [applicationMenu nodeWithChildren:items];
}

MBMenuNode *MBNormalizeProgramMenu(MBMenuNode *root)
{
    MBMenuNode *bar = MBGatherApplicationMenu(root, root.title);
    bar = MBMoveQuitToApplicationMenu(bar, root.title);
    MBMenuNode *first = [bar.children firstObject];
    if (first.children == nil) {
        return bar;
    }
    MBMenuNode *inlined = MBInlineInfoSubmenu(first, first.title);
    if (inlined == first) {
        return bar;
    }
    NSMutableArray *children = [bar.children mutableCopy];
    children[0] = inlined;
    return [bar nodeWithChildren:children];
}
