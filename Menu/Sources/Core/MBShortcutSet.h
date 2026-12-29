/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

@class MBMenuNode;

/* The key combinations Menu grabs desktop-wide (Module "Shortcuts"):
 * which items of the shown menus need a grab, how a key equivalent
 * becomes X key grabs, and what changes between two sets.  Pure: the X
 * thread (MBXGrabs) only turns the answers into requests.  Grabs come from
 * the menus on the bar, whatever source made them (Q230, Q239), and are
 * keyed by key and modifiers, never by an item, so a menu shown again or
 * read again keeps its grabs without an X request (Q244, Q247, Q263). */

/* One combination Menu grabs and the item it chooses. */
@interface MBShortcut : NSObject
/* X keysym of the key (KeySym). */
@property (nonatomic, readonly) unsigned long keysym;
/* AppKit modifier mask (Shift, Control, Alternate, Command). */
@property (nonatomic, readonly) NSUInteger modifiers;
@property (nonatomic, readonly, strong) MBMenuNode *node;
/* The title of the bar menu the item sits in (for the title blink, Q227);
   nil for Menu's own desktop shortcuts. */
@property (nonatomic, readonly, copy) NSString *menuTitle;
/* One of the system menu's: a shortcut of the desktop (Command-Space,
   Shift-Command-Escape) that stays whatever program is in front (Q246). */
@property (nonatomic, readonly) BOOL desktop;
- (instancetype)initWithKeysym:(unsigned long)keysym modifiers:(NSUInteger)modifiers
                          node:(MBMenuNode *)node menuTitle:(NSString *)menuTitle
                       desktop:(BOOL)desktop;
@end

/* The keysym of an AppKit key equivalent: one character (control
   characters by their key, letters lower case), or a keysym name such as
   "F5" or "Page_Up"; 0 for none. */
unsigned long MBKeysymForKeyEquivalent(NSString *key);

/* Whether a combination may be grabbed: a bare or Shift-only key belongs
   to every text field on the desktop, except the function keys (Q238,
   Q262). */
BOOL MBShortcutIsGrabbable(unsigned long keysym, NSUInteger modifiers);

/* The shortcuts of the menus shown on the bar (top-level nodes, the system
   menu first).  The system menu's keys are the desktop's (Q246) and no
   program item may take them (Q252).  An item Menu adds (the added Quit,
   token "quit") is grabbed always.  A program's own items only when they
   ask for it (shortcutViaMenu, Q198), or all of them when takeAll (a
   program without a window has no keyboard, so its keys go through Menu);
   disabled items never, and of items with the same combination the first
   wins, as in AppKit. */
NSArray *MBShortcutsForMenus(NSArray *menus, BOOL takeAll);

/* The X modifier masks of the keyboard: Alt and Super (Command), and the
   lock keys X counts as modifiers (Q251). */
typedef struct {
    unsigned int alt;
    unsigned int command;
    unsigned int numLock;
    unsigned int capsLock;
    unsigned int scrollLock;
} MBModifierMap;

/* The X modifier masks one shortcut is grabbed under, without the locks:
   Command is the Super mask, and Alt too, since the Alt key is the Command
   key on a PC keyboard (Q243, Q261).  One or two masks, as NSNumbers. */
NSArray *MBXMasksForModifiers(NSUInteger modifiers, MBModifierMap map);

/* mask with every combination of the lock keys the keyboard has; returns
   how many it wrote to out (at most 8, Q251). */
int MBLockCombinations(unsigned int mask, MBModifierMap map, unsigned int out[8]);

/* A key event's modifier state without the lock keys, for the lookup. */
unsigned int MBStripLocks(unsigned int state, MBModifierMap map);

/* A grab as one number: keycode and base mask. */
NSNumber *MBGrabKey(unsigned int keycode, unsigned int mask);
unsigned int MBGrabKeyCode(NSNumber *grab);
unsigned int MBGrabKeyMask(NSNumber *grab);

/* What a new set of grabs (grab key -> anything) changes against the
   current one: the keys to let go and the keys to grab, sorted.  A key in
   both stays grabbed and needs no request (Q234, Q247). */
void MBGrabDiff(NSDictionary *current, NSDictionary *next, NSArray **ungrab, NSArray **grab);
