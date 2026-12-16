/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBShortcutSet.h"
#import "MBMenuNode.h"
#import <AppKit/NSEvent.h>
#include <X11/Xlib.h>
#include <X11/keysym.h>

/* The modifiers a shortcut is told apart by; GNUstep sets other bits. */
static const NSUInteger MBShortcutModifiers = NSShiftKeyMask | NSControlKeyMask
                                              | NSAlternateKeyMask | NSCommandKeyMask;

@implementation MBShortcut

- (instancetype)initWithKeysym:(unsigned long)keysym modifiers:(NSUInteger)modifiers
                          node:(MBMenuNode *)node menuTitle:(NSString *)menuTitle
                       desktop:(BOOL)desktop
{
    self = [super init];
    if (self) {
        _keysym = keysym;
        _modifiers = modifiers & MBShortcutModifiers;
        _node = node;
        _menuTitle = [menuTitle copy];
        _desktop = desktop;
    }
    return self;
}

@end

unsigned long MBKeysymForKeyEquivalent(NSString *key)
{
    if ([key length] == 1) {
        unichar c = [key characterAtIndex:0];
        switch (c) {
            case '\r':
            case '\n':
                return XK_Return;
            case '\t':
                return XK_Tab;
            case 0x1B:
                return XK_Escape;
            case '\b':
                return XK_BackSpace;
            case 0x7F:
                return XK_Delete;
            default:
                break;
        }
        /* Keysyms are the code points over Latin-1, so "=" needs no name
           ("equal"). */
        if (c >= 0x20 && c <= 0xFF) {
            return (c >= 'A' && c <= 'Z') ? (unsigned long)(c - 'A' + 'a') : (unsigned long)c;
        }
        return 0;
    }
    if ([key length] == 0) {
        return 0;
    }
    KeySym sym = XStringToKeysym([key UTF8String]);
    return sym == NoSymbol ? 0 : (unsigned long)sym;
}

BOOL MBShortcutIsGrabbable(unsigned long keysym, NSUInteger modifiers)
{
    if (keysym == 0) {
        return NO;
    }
    if ((modifiers & ~(NSUInteger)NSShiftKeyMask & MBShortcutModifiers) == 0) {
        return keysym >= XK_F1 && keysym <= XK_F35;
    }
    return YES;
}

/* What an item's key equivalent grabs: an upper case letter means Shift,
   as in AppKit. */
static MBShortcut *ShortcutOf(MBMenuNode *node, NSString *menuTitle, BOOL desktop)
{
    NSString *key = node.keyEquivalent;
    unsigned long keysym = MBKeysymForKeyEquivalent(key);
    NSUInteger modifiers = node.modifiers & MBShortcutModifiers;
    if ([key length] == 1 && [[NSCharacterSet uppercaseLetterCharacterSet]
                                 characterIsMember:[key characterAtIndex:0]]) {
        modifiers |= NSShiftKeyMask;
    }
    if (!MBShortcutIsGrabbable(keysym, modifiers)) {
        return nil;
    }
    return [[MBShortcut alloc] initWithKeysym:keysym modifiers:modifiers node:node
                                    menuTitle:menuTitle desktop:desktop];
}

static BOOL IsAddedItem(MBMenuNode *node)
{
    return [node.token isKindOfClass:[NSDictionary class]] && node.token[@"quit"] != nil;
}

static void Collect(NSArray *nodes, NSString *menuTitle, BOOL desktop, BOOL takeAll,
                    NSMutableSet *taken, NSMutableArray *found)
{
    for (MBMenuNode *node in nodes) {
        if (node.children != nil) {
            Collect(node.children, menuTitle, desktop, takeAll, taken, found);
            continue;
        }
        if ([node isSeparator] || !node.enabled || [node.keyEquivalent length] == 0) {
            continue;
        }
        if (!desktop && !IsAddedItem(node) && !node.shortcutViaMenu && !takeAll) {
            continue;
        }
        MBShortcut *shortcut = ShortcutOf(node, menuTitle, desktop);
        if (shortcut == nil) {
            continue;
        }
        NSString *combination = [NSString stringWithFormat:@"%lx|%lx", shortcut.keysym,
                                                           (unsigned long)shortcut.modifiers];
        if ([taken containsObject:combination]) {
            continue;
        }
        [taken addObject:combination];
        [found addObject:shortcut];
    }
}

NSArray *MBShortcutsForMenus(NSArray *menus, BOOL takeAll)
{
    NSMutableArray *found = [NSMutableArray array];
    NSMutableSet *taken = [NSMutableSet set];
    /* The desktop's keys first, so no program item can take them. */
    for (int pass = 0; pass < 2; pass++) {
        for (MBMenuNode *menu in menus) {
            BOOL desktop = menu.role == MBMenuRoleSystemMenu;
            if (desktop != (pass == 0)) {
                continue;
            }
            NSArray *items = menu.children ?: @[ menu ];
            Collect(items, desktop ? nil : menu.title, desktop, takeAll, taken, found);
        }
    }
    return found;
}

NSArray *MBXMasksForModifiers(NSUInteger modifiers, MBModifierMap map)
{
    unsigned int alt = map.alt != 0 ? map.alt : Mod1Mask;
    unsigned int base = 0;
    if (modifiers & NSShiftKeyMask) {
        base |= ShiftMask;
    }
    if (modifiers & NSControlKeyMask) {
        base |= ControlMask;
    }
    if (modifiers & NSAlternateKeyMask) {
        base |= alt;
    }
    if (!(modifiers & NSCommandKeyMask)) {
        return @[ @(base) ];
    }
    unsigned int command = map.command != 0 ? map.command : Mod4Mask;
    if ((base | command) == (base | alt)) {
        return @[ @(base | alt) ];
    }
    return @[ @(base | command), @(base | alt) ];
}

int MBLockCombinations(unsigned int mask, MBModifierMap map, unsigned int out[8])
{
    unsigned int locks[3] = { map.numLock, map.capsLock, map.scrollLock };
    int count = 0;
    for (unsigned int combination = 0; combination < 8; combination++) {
        unsigned int value = mask;
        BOOL missing = NO;
        for (int lock = 0; lock < 3; lock++) {
            if (combination & (1u << lock)) {
                missing = missing || locks[lock] == 0;
                value |= locks[lock];
            }
        }
        if (!missing) {
            out[count++] = value;
        }
    }
    return count;
}

unsigned int MBStripLocks(unsigned int state, MBModifierMap map)
{
    return state & ~(map.numLock | map.capsLock | map.scrollLock)
           & (ShiftMask | ControlMask | Mod1Mask | Mod2Mask | Mod3Mask | Mod4Mask | Mod5Mask);
}

NSNumber *MBGrabKey(unsigned int keycode, unsigned int mask)
{
    return @(((unsigned long)keycode << 16) | (mask & 0xFFFF));
}

unsigned int MBGrabKeyCode(NSNumber *grab)
{
    return (unsigned int)([grab unsignedLongValue] >> 16);
}

unsigned int MBGrabKeyMask(NSNumber *grab)
{
    return (unsigned int)([grab unsignedLongValue] & 0xFFFF);
}

void MBGrabDiff(NSDictionary *current, NSDictionary *next, NSArray **ungrab, NSArray **grab)
{
    NSMutableArray *gone = [NSMutableArray array];
    NSMutableArray *added = [NSMutableArray array];
    for (NSNumber *key in current) {
        if (next[key] == nil) {
            [gone addObject:key];
        }
    }
    for (NSNumber *key in next) {
        if (current[key] == nil) {
            [added addObject:key];
        }
    }
    *ungrab = [gone sortedArrayUsingSelector:@selector(compare:)];
    *grab = [added sortedArrayUsingSelector:@selector(compare:)];
}
