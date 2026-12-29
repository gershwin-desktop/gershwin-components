/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBMenuNode.h"

@implementation MBMenuNode

- (instancetype)initWithTitle:(NSString *)title role:(MBMenuRole)role
                keyEquivalent:(NSString *)key modifiers:(NSUInteger)modifiers
                      enabled:(BOOL)enabled state:(MBMenuState)state
                     children:(NSArray *)children token:(id)token
{
    self = [super init];
    if (self) {
        _title = [title copy] ?: @"";
        _role = role;
        _keyEquivalent = [key copy] ?: @"";
        _modifiers = modifiers;
        _enabled = enabled;
        _state = state;
        _children = [children copy];
        _token = token;
    }
    return self;
}

+ (instancetype)separator
{
    return [[self alloc] initWithTitle:@"" role:MBMenuRoleSeparator keyEquivalent:nil
                             modifiers:0 enabled:NO state:MBMenuStateOff children:nil
                                 token:nil];
}

+ (instancetype)itemWithTitle:(NSString *)title token:(id)token
{
    return [self itemWithTitle:title role:MBMenuRoleItem keyEquivalent:nil modifiers:0
                       enabled:YES token:token];
}

+ (instancetype)itemWithTitle:(NSString *)title role:(MBMenuRole)role
                keyEquivalent:(NSString *)key modifiers:(NSUInteger)modifiers
                      enabled:(BOOL)enabled token:(id)token
{
    return [[self alloc] initWithTitle:title role:role keyEquivalent:key modifiers:modifiers
                               enabled:enabled state:MBMenuStateOff children:nil token:token];
}

+ (instancetype)submenuWithTitle:(NSString *)title role:(MBMenuRole)role
                        children:(NSArray *)children token:(id)token
{
    return [[self alloc] initWithTitle:title role:role keyEquivalent:nil modifiers:0
                               enabled:YES state:MBMenuStateOff
                              children:children ?: @[] token:token];
}

- (id)copyWithZone:(NSZone *)zone
{
    (void)zone;
    return self;
}

/* A copy to change before anyone else sees it. */
- (MBMenuNode *)draft
{
    MBMenuNode *node = [[MBMenuNode alloc] initWithTitle:_title role:_role
                                           keyEquivalent:_keyEquivalent modifiers:_modifiers
                                                 enabled:_enabled state:_state
                                                children:_children token:_token];
    node->_submenuTitle = _submenuTitle;
    node->_images = _images;
    node->_iconPath = _iconPath;
    node->_iconFile = _iconFile;
    node->_shortcutViaMenu = _shortcutViaMenu;
    return node;
}

- (instancetype)nodeWithTitle:(NSString *)title
{
    MBMenuNode *node = [self draft];
    node->_title = [title copy] ?: @"";
    return node;
}

- (instancetype)nodeWithChildren:(NSArray *)children
{
    /* The same items give the same value, so a pass that changed nothing
       hands back what it got and the diff stops at a pointer. */
    if (children != nil && _children != nil && [children count] == [_children count]) {
        BOOL same = YES;
        for (NSUInteger i = 0; same && i < [children count]; i++) {
            same = children[i] == _children[i];
        }
        if (same) {
            return self;
        }
    }
    MBMenuNode *node = [self draft];
    node->_children = [children copy];
    return node;
}

- (instancetype)nodeWithEnabled:(BOOL)enabled state:(MBMenuState)state
{
    if (enabled == _enabled && state == _state) {
        return self;
    }
    MBMenuNode *node = [self draft];
    node->_enabled = enabled;
    node->_state = state;
    return node;
}

- (instancetype)nodeWithSubmenuTitle:(NSString *)submenuTitle images:(NSDictionary *)images
                     shortcutViaMenu:(BOOL)shortcutViaMenu
{
    MBMenuNode *node = [self draft];
    node->_submenuTitle = [submenuTitle copy];
    node->_images = [images count] > 0 ? [images copy] : nil;
    node->_shortcutViaMenu = shortcutViaMenu;
    return node;
}

- (instancetype)nodeWithIconPath:(NSString *)iconPath iconFile:(NSString *)iconFile
{
    MBMenuNode *node = [self draft];
    node->_iconPath = [iconPath copy];
    node->_iconFile = [iconFile copy];
    return node;
}

- (BOOL)isSeparator
{
    return _role == MBMenuRoleSeparator;
}

static BOOL Same(id a, id b)
{
    return a == b || [a isEqual:b];
}

/* Everything but enabled, state and the children. */
- (BOOL)hasShapeOf:(MBMenuNode *)other
{
    return _role == other->_role && [_title isEqualToString:other->_title]
        && [_keyEquivalent isEqualToString:other->_keyEquivalent]
        && _modifiers == other->_modifiers && Same(_token, other->_token)
        && Same(_submenuTitle, other->_submenuTitle) && Same(_images, other->_images)
        && Same(_iconPath, other->_iconPath) && Same(_iconFile, other->_iconFile)
        && _shortcutViaMenu == other->_shortcutViaMenu
        && (_children == nil) == (other->_children == nil);
}

- (BOOL)isEqualToNode:(MBMenuNode *)other
{
    return MBMenuDiff(@[ self ], other != nil ? @[ other ] : @[]) == MBMenuChangeNone;
}

- (BOOL)isEqual:(id)object
{
    return [object isKindOfClass:[MBMenuNode class]] && [self isEqualToNode:object];
}

- (NSUInteger)hash
{
    return [_title hash] ^ (NSUInteger)_role;
}

- (NSString *)description
{
    if ([self isSeparator]) {
        return @"-";
    }
    if (_children != nil) {
        return [NSString stringWithFormat:@"%@ %@", _title, _children];
    }
    return _title;
}

@end

MBMenuChange MBMenuDiff(NSArray *shown, NSArray *next)
{
    if ([shown count] != [next count]) {
        return MBMenuChangeStructure;
    }
    MBMenuChange change = MBMenuChangeNone;
    for (NSUInteger i = 0; i < [shown count]; i++) {
        MBMenuNode *a = shown[i];
        MBMenuNode *b = next[i];
        if (![a hasShapeOf:b]) {
            return MBMenuChangeStructure;
        }
        if (a.enabled != b.enabled || a.state != b.state) {
            change = MBMenuChangeStates;
        }
        if (a.children != nil) {
            MBMenuChange inner = MBMenuDiff(a.children, b.children);
            if (inner == MBMenuChangeStructure) {
                return inner;
            }
            change = MAX(change, inner);
        }
    }
    return change;
}

MBMenuState MBMenuStateFromAppKit(NSInteger state)
{
    return state > 0 ? MBMenuStateOn : state < 0 ? MBMenuStateMixed : MBMenuStateOff;
}

NSInteger MBMenuStateToAppKit(MBMenuState state)
{
    return state == MBMenuStateOn ? 1 : state == MBMenuStateMixed ? -1 : 0;
}

MBMenuNode *MBMenuNodeWithStatesOf(MBMenuNode *root, MBMenuNode *states)
{
    if (states == nil || [root.children count] != [states.children count]
        || (root.children == nil) != (states.children == nil)) {
        return root;
    }
    MBMenuNode *node = [root nodeWithEnabled:states.enabled state:states.state];
    if (root.children == nil) {
        return node;
    }
    NSMutableArray *children = [NSMutableArray array];
    for (NSUInteger i = 0; i < [root.children count]; i++) {
        MBMenuNode *child = root.children[i];
        MBMenuNode *theirs = states.children[i];
        if ([child isSeparator] != [theirs isSeparator]) {
            return root;
        }
        [children addObject:[child isSeparator] ? child : MBMenuNodeWithStatesOf(child, theirs)];
    }
    return [node nodeWithChildren:children];
}

static MBMenuNode *WithFlatStates(MBMenuNode *node, NSDictionary *byTitle, int depth)
{
    MBMenuNode *result = node;
    NSArray *entry = [node isSeparator] ? nil : byTitle[node.title];
    if (entry != nil) {
        id enabled = entry[1];
        id state = entry[2];
        result = [node nodeWithEnabled:[enabled isKindOfClass:[NSNumber class]]
                                           ? [enabled boolValue] : node.enabled
                                 state:[state isKindOfClass:[NSNumber class]]
                                           ? MBMenuStateFromAppKit([state integerValue])
                                           : node.state];
    }
    if (node.children == nil || depth > 64) {
        return result;
    }
    NSMutableArray *children = [NSMutableArray array];
    for (MBMenuNode *child in node.children) {
        [children addObject:WithFlatStates(child, byTitle, depth + 1)];
    }
    return [result nodeWithChildren:children];
}

MBMenuNode *MBMenuNodeWithFlatStates(MBMenuNode *root, NSArray *triples)
{
    NSMutableDictionary *byTitle = [NSMutableDictionary dictionary];
    for (id entry in triples) {
        if ([entry isKindOfClass:[NSArray class]] && [entry count] >= 3
            && [entry[0] isKindOfClass:[NSString class]] && [entry[0] length] > 0) {
            byTitle[entry[0]] = entry;
        }
    }
    if ([byTitle count] == 0 || root == nil) {
        return root;
    }
    /* The root is the program's bar, not an item of it. */
    NSMutableArray *children = [NSMutableArray array];
    for (MBMenuNode *child in root.children) {
        [children addObject:WithFlatStates(child, byTitle, 1)];
    }
    return [root nodeWithChildren:children];
}
