/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBGMenuModel.h"
#import "MBMenuNode.h"
#import "MBDBusMenuLayout.h"
#import "MBDBusShortcut.h"
#import "GTKActionTarget.h"

/* A program cannot make Menu follow menus without end (Q179, Q448). */
enum { MBGMenuMaxDepth = 32, MBGMenuMaxGroups = 1024, MBGMenuMaxItems = 4096 };

static NSArray *List(id value, NSUInteger least)
{
    return [value isKindOfClass:[NSArray class]] && [value count] >= least ? value : nil;
}

static BOOL AreNumbers(NSArray *values, NSUInteger count)
{
    for (NSUInteger i = 0; i < count; i++) {
        if (![values[i] isKindOfClass:[NSNumber class]]) {
            return NO;
        }
    }
    return YES;
}

/* The key of the menu numbered in the first two values, nil for none. */
static NSArray *MenuKey(id value)
{
    NSArray *numbers = List(value, 2);
    if (numbers == nil || !AreNumbers(numbers, 2)) {
        return nil;
    }
    return @[ @([numbers[0] unsignedIntValue]), @([numbers[1] unsignedIntValue]) ];
}

static NSArray *OnlyItems(id items)
{
    NSMutableArray *valid = [NSMutableArray array];
    for (id item in List(items, 1)) {
        /* Kept as an empty item: positions of later changes count it. */
        [valid addObject:[item isKindOfClass:[NSDictionary class]] ? item : @{}];
    }
    return valid;
}

static NSString *Text(NSDictionary *item, NSString *key)
{
    id value = item[key];
    return [value isKindOfClass:[NSString class]] && [value length] > 0 ? value : nil;
}

@implementation MBGMenuModel
{
    NSString *_path;
    NSString *_application;
    NSString *_window;
    /* [group, menu] -> its items. */
    NSMutableDictionary *_menus;
    NSMutableOrderedSet *_asked;
    /* Object path -> name -> [enabled, parameter type, [state]]. */
    NSMutableDictionary *_actions;
}

- (instancetype)initWithPath:(NSString *)path application:(NSString *)application
                      window:(NSString *)window
{
    self = [super init];
    if (self) {
        _path = [path copy];
        _application = [application copy];
        _window = [window copy];
        _menus = [NSMutableDictionary dictionary];
        _asked = [NSMutableOrderedSet orderedSet];
        _actions = [NSMutableDictionary dictionary];
    }
    return self;
}

#pragma mark Menus

- (NSArray *)askedGroups
{
    return [_asked array];
}

- (NSArray *)takeGroupsToAsk
{
    NSMutableOrderedSet *wanted = [NSMutableOrderedSet orderedSetWithObject:@0U];
    for (NSArray *items in [_menus allValues]) {
        for (NSDictionary *item in items) {
            for (NSString *link in @[ @":section", @":submenu" ]) {
                NSArray *key = MenuKey(item[link]);
                if (key != nil) {
                    [wanted addObject:key[0]];
                }
            }
        }
    }
    [wanted minusOrderedSet:_asked];
    NSMutableArray *groups = [[[wanted array] sortedArrayUsingSelector:@selector(compare:)]
                                 mutableCopy];
    NSUInteger room = MBGMenuMaxGroups - [_asked count];
    if ([groups count] > room) {
        [groups removeObjectsInRange:NSMakeRange(room, [groups count] - room)];
    }
    [_asked addObjectsFromArray:groups];
    return groups;
}

- (void)addMenus:(id)menus
{
    for (id entry in List(menus, 1)) {
        NSArray *key = MenuKey(entry);
        if (key != nil && List(entry, 3) != nil) {
            _menus[key] = OnlyItems(entry[2]);
        }
    }
}

- (void)applyMenuChanges:(id)changes
{
    for (id change in List(changes, 1)) {
        NSArray *key = MenuKey(change);
        if (key == nil || List(change, 5) == nil || !AreNumbers(change, 4)
            || ![_asked containsObject:key[0]]) {
            continue;
        }
        NSMutableArray *items = [NSMutableArray arrayWithArray:_menus[key]];
        NSUInteger position = [change[2] unsignedIntValue];
        NSUInteger removed = [change[3] unsignedIntValue];
        if (position > [items count] || removed > [items count] - position) {
            continue;
        }
        [items replaceObjectsInRange:NSMakeRange(position, removed)
                withObjectsFromArray:OnlyItems(change[4])];
        _menus[key] = items;
    }
}

#pragma mark Actions

- (NSArray *)actionPaths
{
    NSMutableOrderedSet *paths = [NSMutableOrderedSet orderedSet];
    /* One of each kind: the rules say where it is exported. */
    for (NSString *action in @[ @"app.a", @"win.a", @"unity.a" ]) {
        NSString *path = nil;
        GTKActionTargetResolve(action, _path, _application, _window, NULL, &path);
        [paths addObject:path];
    }
    return [paths array];
}

- (void)setActions:(id)descriptions ofPath:(NSString *)path
{
    if ([descriptions isKindOfClass:[NSDictionary class]]) {
        _actions[path] = [descriptions mutableCopy];
    }
}

- (void)applyActionChanges:(NSArray *)arguments ofPath:(NSString *)path
{
    NSMutableDictionary *actions = _actions[path];
    if (actions == nil || [arguments count] < 4) {
        return;
    }
    for (id name in List(arguments[0], 1)) {
        [actions removeObjectForKey:name];
    }
    if ([arguments[3] isKindOfClass:[NSDictionary class]]) {
        [actions addEntriesFromDictionary:arguments[3]];
    }
    /* Which part of a description each of the two dictionaries changes. */
    for (NSUInteger part = 1; part <= 2; part++) {
        NSDictionary *changed = arguments[part];
        if (![changed isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        for (id name in changed) {
            NSMutableArray *description = [List(actions[name], 3) mutableCopy];
            if (description != nil) {
                description[part == 1 ? 0 : 2] = part == 1 ? changed[name] : @[ changed[name] ];
                actions[name] = description;
            }
        }
    }
}

#pragma mark Nodes

- (MBMenuNode *)nodeFor:(NSDictionary *)item title:(NSString *)title
{
    NSString *action = Text(item, @"action");
    NSString *name = nil;
    NSString *path = nil;
    NSArray *description = nil;
    NSDictionary *token = nil;
    id target = item[@"target"];
    if (action != nil) {
        GTKActionTargetResolve(action, _path, _application, _window, &name, &path);
        description = List(_actions[path][name], 3);
        NSMutableDictionary *parts = [@{ @"gtk": @YES, @"path": path, @"action": name }
                                         mutableCopy];
        if (target != nil && [Text(@{ @"type": description != nil ? description[1] : @"" }, @"type")
                                 length] > 0) {
            parts[@"parameter"] = description[1];
            parts[@"target"] = target;
        }
        token = parts;
    }
    BOOL enabled = GTKActionItemIsEnabled(description);
    NSString *hidden = Text(item, @"hidden-when");
    if (([hidden isEqualToString:@"action-missing"] && description == nil)
        || ([hidden isEqualToString:@"action-disabled"] && !enabled)) {
        return nil;
    }
    NSString *key = nil;
    NSUInteger modifiers = 0;
    NSString *accelerator = Text(item, @"accel") ?: Text(item, @"x-canonical-accel");
    if (accelerator == nil || !MBDBusShortcutFromString(accelerator, &key, &modifiers)) {
        key = nil;
        modifiers = 0;
    }
    return MBDBusMenuItem(title, key, modifiers, enabled,
                          GTKActionItemIsOn(description, target) ? MBMenuStateOn
                                                                 : MBMenuStateOff,
                          token);
}

/* The items of the menu key into nodes; above: the menus it is in. */
- (void)collect:(NSArray *)key above:(NSArray *)above into:(NSMutableArray *)nodes
          count:(NSUInteger *)count
{
    if ([above containsObject:key] || [above count] >= MBGMenuMaxDepth) {
        return;
    }
    NSArray *inside = [above arrayByAddingObject:key];
    BOOL afterSection = NO;
    for (NSDictionary *item in _menus[key]) {
        if (++*count > MBGMenuMaxItems) {
            return;
        }
        NSArray *section = MenuKey(item[@":section"]);
        NSArray *submenu = MenuKey(item[@":submenu"]);
        NSString *title = MBDBusMenuLabel(item[@"label"]);
        NSMutableArray *found = [NSMutableArray array];
        if (section != nil) {
            [self collect:section above:inside into:found count:count];
        } else if (submenu != nil) {
            NSMutableArray *children = [NSMutableArray array];
            [self collect:submenu above:inside into:children count:count];
            NSMutableDictionary *token = [@{ @"gtk": @YES, @"menu": submenu } mutableCopy];
            NSString *opens = Text(item, @"submenu-action");
            if (opens != nil) {
                NSString *name = nil;
                NSString *path = nil;
                GTKActionTargetResolve(opens, _path, _application, _window, &name, &path);
                token[@"opens"] = @{ @"path": path, @"action": name };
            }
            [found addObject:[MBMenuNode submenuWithTitle:title role:MBMenuRoleSubmenu
                                                 children:children token:token]];
        } else if ([title length] > 0) {
            MBMenuNode *node = [self nodeFor:item title:title];
            if (node != nil) {
                [found addObject:node];
            }
        }
        if ([found count] == 0) {
            continue;
        }
        /* A section is set off from what is above and below it. */
        if ([nodes count] > 0 && (section != nil || afterSection)) {
            [nodes addObject:[MBMenuNode separator]];
        }
        [nodes addObjectsFromArray:found];
        afterSection = section != nil;
    }
}

- (MBMenuNode *)root
{
    NSMutableArray *nodes = [NSMutableArray array];
    NSUInteger count = 0;
    [self collect:@[ @0U, @0U ] above:@[] into:nodes count:&count];
    /* A section of the menu bar itself is no line in it. */
    NSMutableArray *menus = [NSMutableArray array];
    for (MBMenuNode *node in nodes) {
        if (![node isSeparator]) {
            [menus addObject:node];
        }
    }
    return [menus count] > 0 ? [MBMenuNode submenuWithTitle:@"" role:MBMenuRoleSubmenu
                                                   children:menus token:nil] : nil;
}

@end
