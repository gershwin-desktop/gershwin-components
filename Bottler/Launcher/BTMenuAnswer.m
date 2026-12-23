/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "BTMenuAnswer.h"
#import "BTMenuTitle.h"
#import "WindowsMenus/MenuLimits.h"

@interface BTMenuAnswerItem : NSObject
{
@public
    unsigned int flags;
    unsigned int mark;
    NSUInteger position;
    NSString *title;
    NSDictionary *shortcut;
    /* Of BTMenuAnswerItem, for an item with a submenu. */
    NSMutableArray *items;
    /* How many items were read below it, with those that are not shown. */
    NSUInteger readCount;
}
@end

@implementation BTMenuAnswerItem

- (void)dealloc
{
    [title release];
    [shortcut release];
    [items release];
    [super dealloc];
}

@end

/* The number up to the next space, which index is moved behind. */
static BOOL scanNumber(NSString *line, NSUInteger *index, unsigned int *number)
{
    unsigned long long value = 0;
    NSUInteger from = *index;
    NSUInteger length = [line length];
    while (from < length && [line characterAtIndex:from] >= '0' && [line characterAtIndex:from] <= '9') {
        value = value * 10 + ([line characterAtIndex:from++] - '0');
        if (value > 0xFFFFFFFFu) {
            return NO;
        }
    }
    if (from == *index || from >= length || [line characterAtIndex:from] != ' ') {
        return NO;
    }
    *index = from + 1;
    *number = (unsigned int)value;
    return YES;
}

static BTMenuAnswerItem *itemFromLine(NSString *line, unsigned int *depth)
{
    BTMenuAnswerItem *item = [[[BTMenuAnswerItem alloc] init] autorelease];
    NSUInteger index = 0;
    if (!scanNumber(line, &index, depth) || !scanNumber(line, &index, &item->flags)
        || !scanNumber(line, &index, &item->mark)) {
        return nil;
    }
    NSString *text = [line substringFromIndex:index];
    if ([text length] > MENU_MAX_TITLE) {
        return nil;
    }
    NSRange tab = [text rangeOfString:@"\t"];
    NSString *title = tab.length == 0 ? text : [text substringToIndex:tab.location];
    item->title = [((item->flags & ITEM_DRAWN)
        ? [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
        : BTMenuTitle(title)) copy];
    /* Some programs separate more than one column; the keys are the last. */
    NSRange last = [text rangeOfString:@"\t" options:NSBackwardsSearch];
    item->shortcut = [(tab.length == 0 ? @{} : BTMenuShortcut([text substringFromIndex:NSMaxRange(last)])) copy];
    /* So do toolkits that draw their menus themselves name a separator. */
    if ([title isEqualToString:@"-"] && !(item->flags & ITEM_SUBMENU)) {
        item->flags |= ITEM_SEPARATOR;
    }
    if (item->flags & ITEM_SUBMENU) {
        item->items = [[NSMutableArray alloc] init];
    }
    return item;
}

@implementation BTMenuAnswer

+ (BTMenuAnswer *)answerWithLines:(NSArray *)lines
{
    if ([lines count] > MENU_MAX_ITEMS) {
        return nil;
    }
    BTMenuAnswerItem *bar = [[[BTMenuAnswerItem alloc] init] autorelease];
    bar->items = [[NSMutableArray alloc] init];
    /* The item each depth goes on in; the bar holds those of depth 0. */
    NSMutableArray *open = [NSMutableArray arrayWithObject:bar];
    for (NSString *line in lines) {
        unsigned int depth = 0;
        BTMenuAnswerItem *item = itemFromLine(line, &depth);
        if (item == nil || depth > MENU_MAX_DEPTH || depth >= [open count]) {
            return nil;
        }
        [open removeObjectsInRange:NSMakeRange(depth + 1, [open count] - depth - 1)];
        BTMenuAnswerItem *parent = [open lastObject];
        item->position = parent->readCount++;
        BOOL separator = (item->flags & ITEM_SEPARATOR) != 0;
        BTMenuAnswerItem *previous = [parent->items lastObject];
        /* An item with neither words nor a place of its own, such as the
           icon of a document window, would be an empty line; without it two
           separators can meet. */
        BOOL shown = separator ? previous != nil && !(previous->flags & ITEM_SEPARATOR) : [item->title length] > 0;
        if (shown) {
            [parent->items addObject:item];
        }
        if (item->items != nil) {
            [open addObject:item];
        }
    }
    BTMenuAnswer *answer = [[[BTMenuAnswer alloc] init] autorelease];
    answer->_items = [bar->items retain];
    return answer;
}

- (void)dealloc
{
    [_items release];
    [super dealloc];
}

- (BOOL)isUsable
{
    for (BTMenuAnswerItem *item in _items) {
        if ([item->items count] > 0) {
            return YES;
        }
    }
    return NO;
}

static BOOL sameItems(NSArray *items, NSArray *others)
{
    unsigned int kind = ITEM_SEPARATOR | ITEM_SUBMENU;
    if ([items count] != [others count]) {
        return NO;
    }
    for (NSUInteger i = 0; i < [items count]; i++) {
        BTMenuAnswerItem *item = [items objectAtIndex:i];
        BTMenuAnswerItem *other = [others objectAtIndex:i];
        if ((item->flags & kind) != (other->flags & kind) || ![item->title isEqual:other->title]
            || ![item->shortcut isEqual:other->shortcut] || !sameItems(item->items, other->items)) {
            return NO;
        }
    }
    return YES;
}

- (BOOL)hasSameItemsAs:(BTMenuAnswer *)other
{
    return other != nil && sameItems(_items, other->_items);
}

static void collectStates(NSArray *items, BOOL enabled, NSMutableDictionary *states)
{
    for (BTMenuAnswerItem *item in items) {
        if (item->flags & ITEM_SEPARATOR) {
            continue;
        }
        NSArray *state = @[item->title, @(enabled && !(item->flags & ITEM_DISABLED)),
                           @((item->flags & ITEM_CHECKED) ? 1 : 0)];
        id other = [states objectForKey:item->title];
        [states setObject:other == nil || [other isEqual:state] ? (id)state : (id)[NSNull null] forKey:item->title];
        collectStates(item->items, enabled, states);
    }
}

- (NSArray *)statesEnabled:(BOOL)enabled
{
    NSMutableDictionary *states = [NSMutableDictionary dictionary];
    collectStates(_items, enabled, states);
    NSMutableArray *result = [NSMutableArray arrayWithArray:[states allValues]];
    [result removeObjectIdenticalTo:[NSNull null]];
    return result;
}

/* taken: the keys that have an item already.  Menu would run both items of
   a pair that names the same ones. */
static NSArray *dictionaries(NSArray *items, BOOL enabled, NSMutableSet *taken)
{
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:[items count]];
    for (BTMenuAnswerItem *item in items) {
        if (item->flags & ITEM_SEPARATOR) {
            [result addObject:@{ @"isSeparator": @YES }];
            continue;
        }
        NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithDictionary:
            @{ @"title": item->title,
               @"enabled": @(enabled && !(item->flags & ITEM_DISABLED)),
               @"state": @((item->flags & ITEM_CHECKED) ? 1 : 0),
               @"keyEquivalent": @"",
               @"keyEquivalentModifierMask": @0 }];
        if (item->items != nil) {
            [entry setObject:@{ @"title": item->title, @"items": dictionaries(item->items, enabled, taken) }
                      forKey:@"submenu"];
        } else {
            [entry addEntriesFromDictionary:item->shortcut];
            if ([entry objectForKey:@"shortcutViaMenu"] != nil) {
                if ([taken containsObject:item->shortcut]) {
                    [entry removeObjectForKey:@"shortcutViaMenu"];
                }
                [taken addObject:item->shortcut];
            }
        }
        [result addObject:entry];
    }
    return result;
}

- (NSDictionary *)menuDataEnabled:(BOOL)enabled
{
    return @{ @"title": @"", @"items": dictionaries(_items, enabled, [NSMutableSet set]),
              /* Read from the program itself, so no other source knows better. */
              @"authoritative": @YES };
}

- (NSString *)commandForPath:(NSArray *)path
{
    NSMutableString *positions = [NSMutableString string];
    BTMenuAnswerItem *item = nil;
    NSArray *items = _items;
    for (id step in path) {
        if (![step isKindOfClass:[NSNumber class]] || [step unsignedIntegerValue] >= [items count]) {
            return nil;
        }
        item = [items objectAtIndex:[step unsignedIntegerValue]];
        items = item->items;
        [positions appendFormat:@" %lu", (unsigned long)item->position];
    }
    if (item == nil || item->items != nil || (item->flags & ITEM_SEPARATOR)) {
        return nil;
    }
    return [NSString stringWithFormat:@"%u%@", item->mark, positions];
}

@end
