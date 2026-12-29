/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBDBusMenuLayout.h"
#import "MBDBusShortcut.h"
#import "MBMenuNode.h"
#import <AppKit/NSEvent.h>

/* Entries kept per program.  Some programs number their items anew each
   time they rebuild a menu (Chromium does on every tab change), so the ids
   seen over a day have no end; a menu has far fewer shortcuts than this. */
static const NSUInteger MBShortcutIdsKept = 512;
static const NSUInteger MBShortcutTitlesKept = 256;

@implementation MBDBusShortcutMemory {
    /* service -> @{ @"items": {id: [key, mods, title]}, @"titles": {title: [key, mods]} } */
    NSMutableDictionary *_services;
    NSMutableArray *_order;
}

- (instancetype)init
{
    if ((self = [super init])) {
        _services = [NSMutableDictionary dictionary];
        _order = [NSMutableArray array];
    }
    return self;
}

- (void)rememberKey:(NSString *)key modifiers:(NSUInteger)modifiers
            service:(NSString *)service item:(NSNumber *)item
{
    [self rememberKey:key modifiers:modifiers service:service item:item title:nil];
}

- (void)rememberKey:(NSString *)key modifiers:(NSUInteger)modifiers
            service:(NSString *)service item:(NSNumber *)item title:(NSString *)title
{
    if (service == nil || item == nil || [key length] == 0) {
        return;
    }
    NSMutableDictionary *entry = _services[service];
    if (entry == nil) {
        /* Programs come and go over a long session. */
        if ([_order count] >= 32) {
            [_services removeObjectForKey:_order[0]];
            [_order removeObjectAtIndex:0];
        }
        entry = [@{ @"items": [NSMutableDictionary dictionary],
                    @"titles": [NSMutableDictionary dictionary] } mutableCopy];
        _services[service] = entry;
        [_order addObject:service];
    }
    NSArray *value = @[ key, @(modifiers), title ?: @"" ];
    NSMutableDictionary *items = entry[@"items"];
    if (![items[item] isEqual:value]) {
        /* At the bound the ids go: they are those of menus rebuilt since,
           and the titles still find the shortcuts of the current ones. */
        if (items[item] == nil && [items count] >= MBShortcutIdsKept) {
            [items removeAllObjects];
        }
        items[item] = value;
        _changes++;
    }
    if ([title length] > 0) {
        NSArray *byTitle = @[ key, @(modifiers) ];
        NSMutableDictionary *titles = entry[@"titles"];
        if (![titles[title] isEqual:byTitle]) {
            if (titles[title] == nil && [titles count] >= MBShortcutTitlesKept) {
                [titles removeAllObjects];
            }
            titles[title] = byTitle;
            _changes++;
        }
    }
}

- (BOOL)recallService:(NSString *)service item:(NSNumber *)item key:(NSString **)key
            modifiers:(NSUInteger *)modifiers
{
    return [self recallService:service item:item title:nil key:key modifiers:modifiers];
}

- (BOOL)recallService:(NSString *)service item:(NSNumber *)item title:(NSString *)title
                  key:(NSString **)key modifiers:(NSUInteger *)modifiers
{
    NSDictionary *entry = service != nil ? _services[service] : nil;
    NSArray *found = item != nil ? entry[@"items"][item] : nil;
    /* An entry made for another title is another item that had this id in
       another window. */
    if (found != nil && [title length] > 0 && [found[2] length] > 0
        && ![found[2] isEqualToString:title]) {
        found = nil;
    }
    if (found == nil && [title length] > 0) {
        found = entry[@"titles"][title];
    }
    if (found == nil) {
        return NO;
    }
    *key = found[0];
    *modifiers = [found[1] unsignedIntegerValue];
    return YES;
}

- (NSUInteger)entriesForService:(NSString *)service
{
    NSDictionary *entry = service != nil ? _services[service] : nil;
    return [entry[@"items"] count] + [entry[@"titles"] count];
}

@end

static BOOL MBIsItem(id item)
{
    return [item isKindOfClass:[NSArray class]] && [item count] >= 3
        && [item[0] isKindOfClass:[NSNumber class]];
}

static NSArray *MBChildren(NSArray *item)
{
    return [item[2] isKindOfClass:[NSArray class]] ? item[2] : @[];
}

NSDictionary *MBDBusItemProperties(id item)
{
    id properties = MBIsItem(item) ? item[1] : nil;
    if ([properties isKindOfClass:[NSDictionary class]]) {
        return properties;
    }
    NSMutableDictionary *merged = [NSMutableDictionary dictionary];
    if ([properties isKindOfClass:[NSArray class]]) {
        for (id entry in properties) {
            if ([entry isKindOfClass:[NSDictionary class]]) {
                [merged addEntriesFromDictionary:entry];
            }
        }
    }
    return merged;
}

NSString *MBDBusMenuLabel(id label)
{
    if (![label isKindOfClass:[NSString class]]) {
        return @"";
    }
    NSMutableString *shown = [NSMutableString string];
    NSUInteger length = [label length];
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [label characterAtIndex:i];
        if (c == '_') {
            if (i + 1 < length && [label characterAtIndex:i + 1] == '_') {
                [shown appendString:@"_"];
                i++;
            }
            continue;
        }
        [shown appendFormat:@"%C", c];
    }
    return shown;
}

static BOOL MBVisible(NSDictionary *properties)
{
    id visible = properties[@"visible"];
    return ![visible isKindOfClass:[NSNumber class]] || [visible boolValue];
}

static BOOL MBIsSubmenu(NSArray *item, NSDictionary *properties)
{
    return [MBChildren(item) count] > 0
        || [properties[@"children-display"] isEqual:@"submenu"];
}

static BOOL MBShortcutOf(NSDictionary *properties, NSString **key, NSUInteger *modifiers)
{
    if (MBDBusShortcutFromProperty(properties[@"shortcut"], key, modifiers)) {
        return YES;
    }
    for (NSString *name in @[ @"accel", @"accelerator", @"key-binding" ]) {
        if (MBDBusShortcutFromString(properties[name], key, modifiers)) {
            return YES;
        }
    }
    return NO;
}

static BOOL MBIsSeparator(NSDictionary *properties)
{
    return [properties[@"type"] isEqual:@"separator"];
}

static NSArray *MBNodesFromChildren(NSArray *parent, NSArray *titles, NSArray *places,
                                    NSString *service, NSString *path,
                                    MBDBusShortcutMemory *memory, NSUInteger depth);

MBMenuNode *MBDBusMenuItem(NSString *title, NSString *key, NSUInteger modifiers, BOOL enabled,
                           MBMenuState state, id token)
{
    /* A foreign program's Control shortcut is shown as Command, the key
       that chooses it from Menu's grab (Q232, Q242). */
    if (modifiers & NSControlKeyMask) {
        modifiers = (modifiers & ~(NSUInteger)NSControlKeyMask) | NSCommandKeyMask;
    }
    MBMenuNode *node = [[MBMenuNode alloc] initWithTitle:title role:MBMenuRoleItem
                                           keyEquivalent:key modifiers:modifiers
                                                 enabled:enabled state:state children:nil
                                                   token:token];
    return [key length] > 0 ? [node nodeWithSubmenuTitle:nil images:nil shortcutViaMenu:YES] : node;
}

/* titles and places are the parent's; place is the item's among the items
   of its title. */
static MBMenuNode *MBNodeFromItem(NSArray *item, NSArray *titles, NSArray *places,
                                  NSUInteger place, NSString *service, NSString *path,
                                  MBDBusShortcutMemory *memory, NSUInteger depth)
{
    NSDictionary *properties = MBDBusItemProperties(item);
    NSString *title = MBDBusMenuLabel(properties[@"label"]);
    titles = [titles arrayByAddingObject:title];
    places = [places arrayByAddingObject:@(place)];
    NSDictionary *token = @{ @"dbus": @YES, @"service": service ?: @"", @"path": path ?: @"",
                             @"id": item[0], @"titles": titles, @"places": places };
    if (MBIsSubmenu(item, properties)) {
        NSArray *children = depth < MBDBusMenuMaxDepth
            ? MBNodesFromChildren(item, titles, places, service, path, memory, depth + 1) : @[];
        return [MBMenuNode submenuWithTitle:title role:MBMenuRoleSubmenu children:children
                                      token:token];
    }
    id enabled = properties[@"enabled"];
    MBMenuState state = MBMenuStateOff;
    id toggle = properties[@"toggle-state"];
    id toggleType = properties[@"toggle-type"];
    if ([toggleType isKindOfClass:[NSString class]] && [toggleType length] > 0
        && [toggle isKindOfClass:[NSNumber class]]) {
        int value = [toggle intValue];
        state = value == 1 ? MBMenuStateOn : (value == 0 ? MBMenuStateOff : MBMenuStateMixed);
    }
    NSString *key = nil;
    NSUInteger modifiers = 0;
    if (MBShortcutOf(properties, &key, &modifiers)) {
        [memory rememberKey:key modifiers:modifiers service:service item:item[0] title:title];
    } else if (![memory recallService:service item:item[0] title:title key:&key
                            modifiers:&modifiers]) {
        key = nil;
    }
    BOOL isEnabled = ![enabled isKindOfClass:[NSNumber class]] || [enabled boolValue];
    return MBDBusMenuItem(title, key, modifiers, isEnabled, state, token);
}

/* The children of parent that are shown.  A program hides items and leaves
   the separators around them: none is shown first, last or next to
   another one. */
static NSArray *MBNodesFromChildren(NSArray *parent, NSArray *titles, NSArray *places,
                                    NSString *service, NSString *path,
                                    MBDBusShortcutMemory *memory, NSUInteger depth)
{
    NSMutableArray *nodes = [NSMutableArray array];
    NSCountedSet *seen = [NSCountedSet set];
    BOOL separatorDue = NO;
    for (id child in MBChildren(parent)) {
        NSDictionary *properties = MBDBusItemProperties(child);
        if (!MBIsItem(child) || !MBVisible(properties)) {
            continue;
        }
        if (MBIsSeparator(properties)) {
            separatorDue = [nodes count] > 0;
            continue;
        }
        if (separatorDue) {
            [nodes addObject:[MBMenuNode separator]];
            separatorDue = NO;
        }
        NSString *title = MBDBusMenuLabel(properties[@"label"]);
        [nodes addObject:MBNodeFromItem(child, titles, places, [seen countForObject:title],
                                        service, path, memory, depth)];
        [seen addObject:title];
    }
    return nodes;
}

MBMenuNode *MBDBusMenuFromLayout(id layout, NSString *service, NSString *path,
                                 MBDBusShortcutMemory *memory)
{
    if (!MBIsItem(layout)) {
        return nil;
    }
    NSArray *menus = MBNodesFromChildren(layout, @[], @[], service, path, memory, 1);
    NSString *title = MBDBusMenuLabel(MBDBusItemProperties(layout)[@"label"]);
    return [MBMenuNode submenuWithTitle:title role:MBMenuRoleSubmenu children:menus token:nil];
}

static void MBCollectHoles(NSArray *item, NSUInteger depth, NSUInteger maxDepth,
                           NSMutableArray *holes)
{
    for (id child in MBChildren(item)) {
        NSDictionary *properties = MBDBusItemProperties(child);
        if (!MBIsItem(child) || !MBVisible(properties)) {
            continue;
        }
        if ([MBChildren(child) count] == 0) {
            if ([properties[@"children-display"] isEqual:@"submenu"]) {
                [holes addObject:child[0]];
            }
        } else if (depth < maxDepth) {
            MBCollectHoles(child, depth + 1, maxDepth, holes);
        }
    }
}

NSArray *MBDBusLayoutHoles(id layout, NSUInteger maxDepth)
{
    NSMutableArray *holes = [NSMutableArray array];
    if (MBIsItem(layout) && maxDepth > 0) {
        MBCollectHoles(layout, 1, maxDepth, holes);
    }
    return holes;
}

/* layout with each item passed through change (which returns its input
   when nothing changes); unchanged parts are kept as they are. */
static id MBMapItems(id layout, NSArray *(^change)(NSArray *item))
{
    if (!MBIsItem(layout)) {
        return layout;
    }
    NSArray *item = change(layout);
    NSArray *children = MBChildren(item);
    NSMutableArray *mapped = nil;
    for (NSUInteger i = 0; i < [children count]; i++) {
        id child = MBMapItems(children[i], change);
        if (child != children[i] && mapped == nil) {
            mapped = [children mutableCopy];
        }
        mapped[i] = child;
    }
    if (mapped == nil) {
        return item;
    }
    return @[ item[0], item[1], mapped ];
}

id MBDBusLayoutReplacingChildren(id layout, NSNumber *itemId, id subtree)
{
    if (!MBIsItem(subtree)) {
        return layout;
    }
    return MBMapItems(layout, ^NSArray *(NSArray *item) {
        return [item[0] isEqual:itemId] ? @[ item[0], item[1], MBChildren(subtree) ] : item;
    });
}

id MBDBusLayoutWithProperties(id layout, NSArray *updated, NSArray *removed)
{
    NSMutableDictionary *changes = [NSMutableDictionary dictionary];
    for (id entry in updated) {
        if ([entry isKindOfClass:[NSArray class]] && [entry count] >= 2
            && [entry[0] isKindOfClass:[NSNumber class]]
            && [entry[1] isKindOfClass:[NSDictionary class]]) {
            changes[entry[0]] = @[ entry[1], @[] ];
        }
    }
    for (id entry in removed) {
        if ([entry isKindOfClass:[NSArray class]] && [entry count] >= 2
            && [entry[0] isKindOfClass:[NSNumber class]]
            && [entry[1] isKindOfClass:[NSArray class]]) {
            NSDictionary *set = [changes[entry[0]] firstObject] ?: @{};
            changes[entry[0]] = @[ set, entry[1] ];
        }
    }
    if ([changes count] == 0) {
        return layout;
    }
    return MBMapItems(layout, ^NSArray *(NSArray *item) {
        NSArray *change = changes[item[0]];
        if (change == nil) {
            return item;
        }
        NSMutableDictionary *properties = [MBDBusItemProperties(item) mutableCopy];
        [properties addEntriesFromDictionary:change[0]];
        [properties removeObjectsForKeys:change[1]];
        return @[ item[0], properties, MBChildren(item) ];
    });
}

NSNumber *MBDBusLayoutItemAt(id layout, NSArray *titles, NSArray *places)
{
    if ([titles count] == 0 || [places count] != [titles count]) {
        return nil;
    }
    NSArray *current = MBIsItem(layout) ? layout : nil;
    for (NSUInteger i = 0; i < [titles count]; i++) {
        NSUInteger skip = [places[i] unsignedIntegerValue];
        NSArray *match = nil;
        for (id child in MBChildren(current)) {
            NSDictionary *properties = MBDBusItemProperties(child);
            if (MBIsItem(child) && MBVisible(properties) && !MBIsSeparator(properties)
                && [MBDBusMenuLabel(properties[@"label"]) isEqualToString:titles[i]]
                && skip-- == 0) {
                match = child;
                break;
            }
        }
        if (match == nil) {
            return nil;
        }
        current = match;
    }
    return current[0];
}

NSArray *MBDBusLayoutItem(id layout, NSNumber *itemId)
{
    if (!MBIsItem(layout)) {
        return nil;
    }
    if ([layout[0] isEqual:itemId]) {
        return layout;
    }
    for (id child in MBChildren(layout)) {
        NSArray *found = MBDBusLayoutItem(child, itemId);
        if (found != nil) {
            return found;
        }
    }
    return nil;
}
