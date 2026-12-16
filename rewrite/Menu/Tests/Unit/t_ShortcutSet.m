/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Which key grabs the menus on the bar need and what a change of menus
   changes (Module "Shortcuts"): key equivalents to keysyms, the grab rule
   (Q238, Q262), the desktop's keys (Q246, Q252), the program's keys only
   on request or when it has no window (Q198), the first enabled item of a
   combination winning, the added Quit, Command as Super and Alt (Q243,
   Q261), the lock combinations (Q251), and the diff (Q234, Q247).
   Headless. */

#import <Foundation/Foundation.h>
#import <AppKit/NSEvent.h>
#import "Testing.h"
#import "MBMenuNode.h"
#import "MBShortcutSet.h"
#include <X11/Xlib.h>
#include <X11/keysym.h>

static MBMenuNode *Key(NSString *title, NSString *key, NSUInteger modifiers, BOOL enabled)
{
    return [MBMenuNode itemWithTitle:title role:MBMenuRoleItem keyEquivalent:key
                           modifiers:modifiers enabled:enabled
                               token:@{@"native": @YES, @"window": @0, @"path": @[ title ]}];
}

static MBMenuNode *Menu(NSString *title, NSArray *items)
{
    return [MBMenuNode submenuWithTitle:title role:MBMenuRoleSubmenu children:items token:nil];
}

static MBMenuNode *SystemMenu(void)
{
    MBMenuNode *search = [MBMenuNode itemWithTitle:@"Search..." role:MBMenuRoleItem
                                     keyEquivalent:@" " modifiers:NSCommandKeyMask enabled:YES
                                             token:@{@"command": @"search"}];
    MBMenuNode *forceQuit = [MBMenuNode itemWithTitle:@"Force Quit..." role:MBMenuRoleItem
                                        keyEquivalent:@"\033"
                                            modifiers:NSCommandKeyMask | NSShiftKeyMask
                                              enabled:YES token:@{@"command": @"forceQuit"}];
    MBMenuNode *about = [MBMenuNode itemWithTitle:@"About This Computer"
                                            token:@{@"command": @"about"}];
    return [MBMenuNode submenuWithTitle:@"System" role:MBMenuRoleSystemMenu
                               children:@[ search, about, forceQuit ] token:nil];
}

/* "title:keysym:modifiers" of each shortcut, in order. */
static NSString *Describe(NSArray *shortcuts)
{
    NSMutableArray *parts = [NSMutableArray array];
    for (MBShortcut *shortcut in shortcuts) {
        [parts addObject:[NSString stringWithFormat:@"%@:%lx:%lx%@", shortcut.node.title,
                                   shortcut.keysym, (unsigned long)shortcut.modifiers,
                                   shortcut.desktop ? @"!" : @""]];
    }
    return [parts componentsJoinedByString:@" "];
}

static MBShortcut *Find(NSArray *shortcuts, NSString *title)
{
    for (MBShortcut *shortcut in shortcuts) {
        if ([shortcut.node.title isEqualToString:title]) {
            return shortcut;
        }
    }
    return nil;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    const NSUInteger cmd = NSCommandKeyMask;

    START_SET("key equivalents to keysyms")
        PASS(MBKeysymForKeyEquivalent(@"n") == XK_n, "a letter");
        PASS(MBKeysymForKeyEquivalent(@"N") == XK_n, "an upper case letter is the same key");
        PASS(MBKeysymForKeyEquivalent(@"=") == XK_equal && MBKeysymForKeyEquivalent(@",") == XK_comma,
             "punctuation by its code point, no name needed");
        PASS(MBKeysymForKeyEquivalent(@" ") == XK_space, "space");
        PASS(MBKeysymForKeyEquivalent(@"\033") == XK_Escape
             && MBKeysymForKeyEquivalent(@"\r") == XK_Return
             && MBKeysymForKeyEquivalent(@"\t") == XK_Tab
             && MBKeysymForKeyEquivalent(@"\b") == XK_BackSpace
             && MBKeysymForKeyEquivalent(@"\177") == XK_Delete,
             "control characters by their keys");
        PASS(MBKeysymForKeyEquivalent(@"F5") == XK_F5
             && MBKeysymForKeyEquivalent(@"Page_Up") == XK_Page_Up,
             "keysym names");
        PASS(MBKeysymForKeyEquivalent(@"") == 0 && MBKeysymForKeyEquivalent(nil) == 0
             && MBKeysymForKeyEquivalent(@"NoSuchKeyName") == 0,
             "no key, no keysym");
    END_SET("key equivalents to keysyms")

    START_SET("the grab rule")
        PASS(!MBShortcutIsGrabbable(XK_n, 0), "a bare key belongs to text fields (Q238)");
        PASS(!MBShortcutIsGrabbable(XK_n, NSShiftKeyMask), "so does a Shift-only key");
        PASS(MBShortcutIsGrabbable(XK_F5, 0) && MBShortcutIsGrabbable(XK_F10, NSShiftKeyMask),
             "function keys are the exception");
        PASS(MBShortcutIsGrabbable(XK_n, cmd) && MBShortcutIsGrabbable(XK_n, NSControlKeyMask)
             && MBShortcutIsGrabbable(XK_n, NSAlternateKeyMask),
             "a key with Command, Control or Alt is grabbed");
        PASS(!MBShortcutIsGrabbable(0, cmd), "no keysym, no grab");
    END_SET("the grab rule")

    START_SET("the shortcuts of the shown menus")
        MBMenuNode *system = SystemMenu();
        MBMenuNode *file = Menu(@"File", @[ Key(@"New", @"n", cmd, YES),
                                            Key(@"Run Command...", @"n", cmd, NO),
                                            Key(@"New Tab", @"t", cmd, YES),
                                            Key(@"Duplicate", @"n", cmd, YES),
                                            Key(@"Plain", @"p", 0, YES),
                                            Key(@"Find Everywhere", @" ", cmd, YES),
                                            Key(@"Save All", @"S", cmd, YES) ]);
        MBMenuNode *edit = Menu(@"Edit", @[ Menu(@"Find", @[ Key(@"Find Next", @"g", cmd, YES) ]) ]);
        NSArray *menus = @[ system, file, edit ];

        NSArray *window = MBShortcutsForMenus(menus, NO);
        PASS_EQUAL(Describe(window), @"Search...:20:100000! Force Quit...:ff1b:120000!",
                   "a program with the keyboard keeps its own keys; the desktop's stay (Q246)");

        NSArray *all = MBShortcutsForMenus(menus, YES);
        PASS(Find(all, @"New") != nil && Find(all, @"New Tab") != nil
             && Find(all, @"Find Next") != nil,
             "a program without a window gives Menu every key, submenus too");
        PASS(Find(all, @"Run Command...") == nil, "a disabled item is never grabbed");
        PASS(Find(all, @"Duplicate") == nil,
             "of items with the same combination the first enabled one wins");
        PASS(Find(all, @"Plain") == nil, "an item without a modifier is not grabbed (Q262)");
        PASS(Find(all, @"Find Everywhere") == nil,
             "Command-Space stays the desktop's whatever a program asks (Q252)");
        PASS([Find(all, @"Search...") node] == [[system children] objectAtIndex:0]
             && [Find(all, @"Search...") desktop],
             "the system menu's key is a desktop shortcut");
        PASS([Find(all, @"Save All") modifiers] == (cmd | NSShiftKeyMask)
             && [Find(all, @"Save All") keysym] == XK_s,
             "an upper case key equivalent means Shift");
        PASS_EQUAL([Find(all, @"Find Next") menuTitle], @"Edit",
                   "a shortcut knows the bar menu it sits in, for the blink");
        PASS([Find(all, @"Search...") menuTitle] == nil, "the desktop's shortcuts blink nothing");

        MBMenuNode *viaMenu = [Key(@"Copy", @"c", cmd, YES) nodeWithSubmenuTitle:nil images:nil
                                                                shortcutViaMenu:YES];
        NSArray *asked = MBShortcutsForMenus(@[ system, Menu(@"Edit", @[ viaMenu ]) ], NO);
        PASS(Find(asked, @"Copy") != nil,
             "an item that asks for Menu's grab gets it while the program has the keyboard (Q198)");

        MBMenuNode *quit = [MBMenuNode itemWithTitle:@"Quit Xterm" role:MBMenuRoleQuit
                                       keyEquivalent:@"q" modifiers:cmd enabled:YES
                                               token:@{@"quit": @{@"window": @5}}];
        MBMenuNode *added = [MBMenuNode submenuWithTitle:@"Xterm" role:MBMenuRoleApplicationMenu
                                                children:@[ quit ] token:nil];
        NSArray *withAdded = MBShortcutsForMenus(@[ system, added ], NO);
        PASS([Find(withAdded, @"Quit Xterm") node] == quit && ![Find(withAdded, @"Quit Xterm") desktop],
             "the Quit Menu adds is grabbed (Command-Q, Q263)");
        PASS([MBShortcutsForMenus(@[], YES) count] == 0, "no menus, no shortcuts");
    END_SET("the shortcuts of the shown menus")

    START_SET("modifier mapping")
        MBModifierMap map = { Mod1Mask, Mod4Mask, Mod2Mask, LockMask, 0 };
        PASS_EQUAL(MBXMasksForModifiers(cmd, map), (@[ @(Mod4Mask), @(Mod1Mask) ]),
                   "Command is Super and Alt, the Command key of a PC keyboard (Q243, Q261)");
        PASS_EQUAL(MBXMasksForModifiers(cmd | NSShiftKeyMask, map),
                   (@[ @(Mod4Mask | ShiftMask), @(Mod1Mask | ShiftMask) ]),
                   "with Shift on both");
        PASS_EQUAL(MBXMasksForModifiers(NSAlternateKeyMask | NSControlKeyMask, map),
                   (@[ @(Mod1Mask | ControlMask) ]), "Alt and Control as they are");
        MBModifierMap unknown = { 0, 0, 0, LockMask, 0 };
        PASS_EQUAL(MBXMasksForModifiers(cmd, unknown), (@[ @(Mod4Mask), @(Mod1Mask) ]),
                   "Mod4 and Mod1 where the keyboard does not say");
        MBModifierMap same = { Mod1Mask, Mod1Mask, 0, LockMask, 0 };
        PASS_EQUAL(MBXMasksForModifiers(cmd, same), (@[ @(Mod1Mask) ]),
                   "one mask when Super and Alt are the same modifier");
    END_SET("modifier mapping")

    START_SET("lock combinations")
        MBModifierMap map = { Mod1Mask, Mod4Mask, Mod2Mask, LockMask, 0 };
        unsigned int masks[8];
        int count = MBLockCombinations(Mod1Mask, map, masks);
        PASS(count == 4, "Num Lock and Caps Lock give four combinations");
        BOOL all = YES;
        unsigned int expected[4] = { Mod1Mask, Mod1Mask | Mod2Mask, Mod1Mask | LockMask,
                                     Mod1Mask | Mod2Mask | LockMask };
        for (int i = 0; i < 4 && count == 4; i++) {
            all = all && masks[i] == expected[i];
        }
        PASS(all, "the shortcut with every lock on and off (Q251)");
        MBModifierMap three = { Mod1Mask, Mod4Mask, Mod2Mask, LockMask, Mod5Mask };
        PASS(MBLockCombinations(ControlMask, three, masks) == 8, "three locks give eight");
        PASS(MBStripLocks(Mod1Mask | Mod2Mask | LockMask, map) == Mod1Mask,
             "the locks are left out when a key is looked up");
        PASS(MBStripLocks(Mod1Mask | (1u << 13), map) == Mod1Mask,
             "and so are the bits above the modifiers (keyboard group)");
    END_SET("lock combinations")

    START_SET("the diff")
        NSNumber *a = MBGrabKey(57, Mod1Mask);
        NSNumber *b = MBGrabKey(57, Mod4Mask);
        NSNumber *c = MBGrabKey(28, Mod1Mask);
        PASS(MBGrabKeyCode(c) == 28 && MBGrabKeyMask(c) == Mod1Mask, "a grab key keeps both parts");
        NSArray *ungrab = nil;
        NSArray *grab = nil;
        MBGrabDiff(@{a: @"New", b: @"New"}, @{b: @"Open", c: @"Copy"}, &ungrab, &grab);
        PASS_EQUAL(ungrab, (@[ a ]), "a key the new menus do not use is let go");
        PASS_EQUAL(grab, (@[ c ]), "a key they add is grabbed");
        MBGrabDiff(@{a: @"New", c: @"Copy"}, @{a: @"New of another window", c: @"Copy"}, &ungrab,
                   &grab);
        PASS([ungrab count] == 0 && [grab count] == 0,
             "the same keys for other items need no request (Q234, Q244, Q247)");
        MBGrabDiff(@{}, @{}, &ungrab, &grab);
        PASS([ungrab count] == 0 && [grab count] == 0, "nothing to nothing");
    END_SET("the diff")

    [pool release];
    return 0;
}
