/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "MBXThread.h"

@class MBShortcut;

/* The character a key pressed while a bar menu is open is handed to the
   menu as (the theme's menu tracking moves with the arrows, chooses with
   Return or Space, closes with Escape), or 0 for a key that is swallowed:
   neither the menu nor the program behind it sees it.  Keys with Control
   or Command (Mod1) are swallowed too (Q240). */
unichar MBTrackingCharacterForKey(unsigned long keysym, unsigned int state);

@protocol MBXGrabsDelegate <NSObject>
/* On the main thread: a grabbed combination was pressed. */
- (void)grabsChoseShortcut:(MBShortcut *)shortcut;
/* On the main thread: a key for the open menu (MBTrackingCharacterForKey). */
- (void)grabsReadMenuKey:(unichar)character keycode:(unsigned int)keycode;
/* On the main thread: the power key went down (YES) or up (NO). */
- (void)grabsPowerKeyPressed:(BOOL)pressed;
/* On the main thread: desktop shortcuts another program holds (Q228). */
- (void)grabsRefusedShortcuts:(NSArray *)shortcuts;
/* On the main thread: a hardware key (grabHardwareKeys:) went down. */
- (void)grabsPressedHardwareKey:(unsigned long)keysym;
@end

/* The keyboard on the X thread's connection (ARCHITECTURE.md section 2,
 * Module "Shortcuts"): the key grabs made from the shown menus, applied as
 * a diff in one batch per change (Q234, Q247, Q250), the keyboard grab
 * while a bar menu is open (Q240), the power key (Q256), and the key
 * events of all three.  Every
 * method but the initializer runs on the X thread; results go to the
 * delegate on the main thread through post. */
@interface MBXGrabs : NSObject <MBXKeyHandler>

- (instancetype)initWithDelegate:(id<MBXGrabsDelegate>)delegate
                            post:(void (^)(void (^block)(void)))post;

/* The X thread's connection, given once its thread runs; reads the
   modifier map.  Called again after a MappingNotify: the grabs are made
   again for the new keyboard. */
- (void)attachDisplay:(Display *)display;

/* Grabs what the shown menus need (MBShortcutsForMenus); windowlessPID:
   the program whose application menus are shown (0 for none), whose keys
   all go through Menu while none of its windows has the keyboard. */
- (void)grabMenus:(NSArray *)menus windowlessPID:(pid_t)pid;

/* The keyboard for an open menu: its keys come as menu keys until it is
   let go.  A refused grab (another program holds the keyboard) leaves the
   menu working by mouse. */
- (void)grabKeyboard;
- (void)ungrabKeyboard;

/* The media keys (S9, Q337): each keysym (NSNumber) is grabbed with any
   modifier on every key that carries it, as long as Menu runs and again
   after the keyboard changed, whatever menus are shown; a press is
   reported by its keysym, also while a menu is open. */
- (void)grabHardwareKeys:(NSArray *)keysyms;

/* A KeyPress or KeyRelease the X thread read. */
- (void)handleKeyEvent:(XKeyEvent *)event;

/* For the tests: the grabs held now (MBGrabKey -> MBShortcut). */
@property (nonatomic, readonly) NSDictionary *grabs;
@property (nonatomic, readonly) BOOL keyboardGrabbed;

@end
