/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBNormalizeMenu.h"
#import "MBMenuNode.h"
#import "MenuQuitPolicy.h"
#import <AppKit/NSEvent.h>

/* The application menu rules (tested case by case in t_NormalizeMenu),
   on values instead of NSMenus, so the source's tree is never changed. */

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

/* A new application menu named name. */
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

/* menu without its first Quit (not one in a submenu), and without the
   separator that kept it apart and would be left dangling; nil when menu
   holds no Quit. */
static MBMenuNode *TakeQuit(MBMenuNode *menu, MBMenuNode **quit)
{
    NSMutableArray *items = [menu.children mutableCopy];
    NSUInteger at = [items indexOfObjectPassingTest:^BOOL(MBMenuNode *item, NSUInteger i,
                                                          BOOL *stop) {
        (void)i;
        (void)stop;
        return MBNodeIsQuit(item);
    }];
    if (at == NSNotFound) {
        return nil;
    }
    *quit = items[at];
    [items removeObjectAtIndex:at];
    if (at > 0 && [items[at - 1] isSeparator] && (at == [items count] || [items[at] isSeparator])) {
        [items removeObjectAtIndex:at - 1];
    }
    return [menu nodeWithChildren:items];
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
    MBMenuNode *quit = nil;
    MBMenuNode *file = TakeQuit(bar[fileIndex], &quit);
    if (file == nil) {
        return root;
    }
    bar[fileIndex] = file;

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
            item = [item nodeWithTitle:[NSString stringWithFormat:
                NSLocalizedString(@"About %@", @"Info item of a program's application menu, named after the program"), name]];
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

static BOOL HaveQuit(NSArray *menus, int depth)
{
    if (depth > 8) {
        return NO;
    }
    for (MBMenuNode *item in menus) {
        if (MBNodeIsQuit(item) || (item.children != nil && HaveQuit(item.children, depth + 1))) {
            return YES;
        }
    }
    return NO;
}

BOOL MBMenusHaveQuit(NSArray *menus)
{
    return HaveQuit(menus, 0);
}

static NSString *QuitTitle(NSString *name)
{
    return [NSString stringWithFormat:
        NSLocalizedString(@"Quit %@", @"Quit item Menu adds for a program without one"), name];
}

MBMenuNode *MBAddedApplicationMenu(NSDictionary *record, NSString *name, BOOL key)
{
    MBMenuNode *quit = [MBMenuNode itemWithTitle:QuitTitle(name) role:MBMenuRoleQuit
                                   keyEquivalent:key ? @"q" : nil
                                       modifiers:key ? NSCommandKeyMask : 0
                                         enabled:YES token:@{@"quit": record ?: @{}}];
    return [MBMenuNode submenuWithTitle:name role:MBMenuRoleApplicationMenu
                               children:@[ quit ] token:nil];
}

MBMenuNode *MBApplyQuitPolicy(MBMenuNode *root, NSDictionary *record, NSString *name)
{
    if (root == nil || [name length] == 0 || !MenuQuitAddsMenuForRecord(record)) {
        return root;
    }
    NSMutableArray *bar = [root.children mutableCopy] ?: [NSMutableArray array];
    if (!MBMenusHaveQuit(bar)) {
        /* A terminal with menus of its own keeps Command-Q (Alt-Q) for
           itself; one without any (xterm) gets the key (Q273). */
        BOOL key = MenuQuitAddedQuitTakesKey(record, [bar count] > 0);
        [bar insertObject:MBAddedApplicationMenu(record, name, key) atIndex:0];
        return [root nodeWithChildren:bar];
    }
    /* Only the first menu's own Quit moves, and only when that menu is not
       the program's application menu already; terminals keep theirs. */
    MBMenuNode *first = [bar firstObject];
    NSArray *names = @[ name, record[@"class"] ?: @"", record[@"instance"] ?: @"" ];
    if (!MenuQuitAddsQuitForRecord(record) || first.children == nil
        || MenuQuitTitleNamesApplication(first.title, names)) {
        return root;
    }
    MBMenuNode *quit = nil;
    MBMenuNode *file = TakeQuit(first, &quit);
    if (file == nil) {
        return root;
    }
    /* The moved item keeps the program's token and key. */
    bar[0] = file;
    [bar insertObject:[MBMenuNode submenuWithTitle:name role:MBMenuRoleApplicationMenu
                                          children:@[ [quit nodeWithTitle:QuitTitle(name)] ]
                                             token:nil]
              atIndex:0];
    return [root nodeWithChildren:bar];
}

MBMenuNode *MBRetitleFileMenu(MBMenuNode *root)
{
    NSMutableArray *menus = [NSMutableArray array];
    for (MBMenuNode *menu in root.children) {
        /* A submenu title of its own would be drawn in place of the title. */
        BOOL retitle = menu.children != nil
            && [(menu.submenuTitle ?: menu.title) isEqualToString:@"Datei"];
        [menus addObject:retitle
            ? [[menu nodeWithTitle:@"Ablage"] nodeWithSubmenuTitle:nil images:menu.images
                                                   shortcutViaMenu:menu.shortcutViaMenu]
            : menu];
    }
    return root.children != nil ? [root nodeWithChildren:menus] : root;
}

MBMenuNode *MBNormalizeMenuForBar(MBMenuNode *root, BOOL native, NSDictionary *record,
                                  NSString *name)
{
    if (root == nil) {
        return nil;
    }
    if (native) {
        root = MBNormalizeProgramMenu(root);
    } else if ([root.title length] == 0) {
        /* A DBusMenu layout root has no label; the bar's own menu (never
           drawn, the inspector reports it) gets the title "App Menu". */
        root = [root nodeWithTitle:@"App Menu"];
    }
    root = MBRetitleFileMenu(root);
    return record != nil ? MBApplyQuitPolicy(root, record, name) : root;
}
