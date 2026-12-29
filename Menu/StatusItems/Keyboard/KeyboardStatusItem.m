/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The keyboard layout on the bar (its code, "DE", "US"), and a menu of the
 * layouts the person chose in the Keyboard pane to switch between.  With
 * fewer than two there is nothing to switch, and the item takes no room. */

#import "StatusItemRefresh.h"
#import "KeyboardBackend.h"
#import <dispatch/dispatch.h>

@interface KeyboardStatusItem : NSObject
@property (nonatomic, readonly) NSStatusItem *item;
- (void)refresh;
/* Whether layouts can be switched (setxkbmap is there), and what the
   Keyboard pane saved, one method each, so a test can answer. */
- (BOOL)canSwitchLayouts;
- (NSDictionary *)savedPreferences;
- (NSArray *)menuLayouts;
@end

@implementation KeyboardStatusItem
{
    /* Read from base.lst once, off the main thread: the file is large. */
    NSDictionary *_layoutNames;
    NSDictionary *_variantsByLayout;
    /* What the X server uses, for a person who never picked a layout. */
    NSString *_liveLayout;
    NSString *_liveVariant;
    NSDictionary *_saved;
}

- (instancetype)init
{
    if (![self canSwitchLayouts]) {
        return nil;
    }
    self = [super init];
    _item = StatusItemMake(self, NSLocalizedString(@"Keyboard", nil));
    if (_item == nil) {
        return nil;
    }
    /* The Keyboard pane runs in another process; this is how its
       changes reach the bar at once. */
    [[NSDistributedNotificationCenter defaultCenter]
        addObserver:self selector:@selector(refresh)
               name:KeyboardBackendPreferencesDidChangeNotification object:nil];
    [self refresh];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSDictionary *variants = nil;
        NSDictionary *names = [KeyboardBackend availableLayouts:&variants];
        NSDictionary *live = [KeyboardBackend currentXkbSettings];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_layoutNames = names;
            self->_variantsByLayout = variants;
            /* With several layouts configured the first is in use. */
            self->_liveLayout = [[live[@"layout"] componentsSeparatedByString:@","] firstObject];
            self->_liveVariant = [[live[@"variant"] componentsSeparatedByString:@","] firstObject];
            [self refresh];
        });
    });
    return self;
}

- (void)dealloc
{
    [[NSDistributedNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)canSwitchLayouts
{
    return [KeyboardBackend findSetxkbmap] != nil;
}

- (NSDictionary *)savedPreferences
{
    return [KeyboardBackend savedPreferences];
}

- (NSArray *)menuLayouts
{
    return [KeyboardBackend menuLayouts];
}

- (NSString *)currentLayout
{
    return _saved[@"layout"] ?: _liveLayout;
}

- (NSString *)currentVariant
{
    return _saved[@"layout"] != nil ? _saved[@"variant"] : _liveVariant;
}

- (void)refresh
{
    _saved = [self savedPreferences];
    if ([[self menuLayouts] count] < 2) {
        StatusItemShow(_item, nil, nil, nil);
        return;
    }
    NSString *layout = [self currentLayout];
    NSString *title = layout != nil ? [layout uppercaseString]
                                    : NSLocalizedString(@"Keyboard",
                                                        @"Keyboard extra: title when no layout is saved");
    StatusItemShow(_item, title, nil, nil);
}

- (NSString *)nameOfLayout:(NSString *)layout variant:(NSString *)variant
{
    for (NSDictionary *entry in [variant length] > 0 ? _variantsByLayout[layout] : nil) {
        if ([entry[@"code"] isEqualToString:variant]) {
            return entry[@"description"];
        }
    }
    return _layoutNames[layout] ?: layout;
}

- (void)addLayout:(NSString *)layout variant:(NSString *)variant to:(NSMenu *)menu
{
    NSMenuItem *line = StatusItemAddLine(menu, [self nameOfLayout:layout variant:variant],
                                         @selector(selectLayout:), self);
    NSDictionary *entry = [variant length] > 0 ? @{@"layout": layout, @"variant": variant}
                                               : @{@"layout": layout};
    [line setRepresentedObject:entry];
    if ([KeyboardBackend menuLayouts:@[ entry ] containLayout:[self currentLayout]
                             variant:[self currentVariant]]) {
        [line setState:NSOnState];
    }
}

- (void)fillMenu:(NSMenu *)menu
{
    NSArray *chosen = [self menuLayouts];
    /* The layout in use is always listed, checked, so the menu says what
       is active even before the person puts layouts into it. */
    NSString *current = [self currentLayout];
    if (current != nil
        && ![KeyboardBackend menuLayouts:chosen containLayout:current variant:[self currentVariant]]) {
        [self addLayout:current variant:[self currentVariant] to:menu];
    }
    for (NSDictionary *entry in chosen) {
        [self addLayout:entry[@"layout"] variant:entry[@"variant"] to:menu];
    }
    [menu addItem:[NSMenuItem separatorItem]];
    [menu addItem:StatusItemPreferencesItem(@"Keyboard", NSLocalizedString(@"Keyboard",
                                                    @"Menu extra: the name of the extra's pane"))];
}

- (void)selectLayout:(NSMenuItem *)sender
{
    NSString *layout = [sender representedObject][@"layout"];
    NSString *variant = [sender representedObject][@"variant"];
    NSDictionary *saved = [self savedPreferences];
    NSString *options = saved[@"options"];
    BOOL swap = [KeyboardBackend needsISOKeySwapForKeyboardType:saved[@"keyboardType"]
        commandKeyboard:[saved[KeyboardBackendCommandKeyboardKey] boolValue]];
    /* setxkbmap takes a while; the bar must not wait for it. */
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSString *error = nil;
        BOOL done = [KeyboardBackend applyLayout:layout variant:variant options:options
                                       setxkbmap:[KeyboardBackend findSetxkbmap] error:&error];
        if (done && swap) {
            [KeyboardBackend applyISOKeySwap];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!done) {
                NSLog(@"Keyboard: could not set the layout %@: %@", layout, error);
                NSBeep();
                return;
            }
            [KeyboardBackend persistLayout:layout variant:variant];
            [self refresh];
        });
    });
}

@end
