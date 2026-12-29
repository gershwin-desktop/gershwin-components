/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* A read-only view into the running Menu for tests.
 *
 * The scenario suite in Menu/Tests/AB runs its scenarios against a Menu and
 * checks what it shows, or compares two builds of Menu.  Pictures of the
 * bar cannot tell "the same menu drawn differently" from "another menu",
 * and they say nothing about timing, so Menu answers questions here: what
 * the bar shows and for whom, the menu as a tree, the status items, and
 * when focus changes and menus arrived.
 *
 * Off unless the default MenuInspectorEnabled is YES (for example started
 * as "Menu -MenuInspectorEnabled YES").  It changes nothing in Menu: it
 * only reads, on the main thread, when asked.  The scenarios and the
 * menu-inspect tool of Tests/AB read the keys of the answers, so a changed
 * key changes them too. */

extern NSString *const MenuInspectorServiceName;

@protocol MenuInspecting
/* What the bar shows now: "implementation", "time", the bar state
   (MBBarStateProperties), "menu" (describeBarMenu:), "extras" (the status
   items) and "barFrame". */
- (bycopy NSDictionary *)snapshot;
/* The events noted since `index` (the "next" value of the previous
   answer, 0 at first): {"events": [...], "next": n}. */
- (bycopy NSDictionary *)eventsSince:(unsigned long)index;
@end

/* Where the inspector reads what the bar shows.  The controller of the bar
   provides it, so the inspector depends on no class of the bar. */
@protocol MenuInspectorSource
- (NSDictionary *)inspectorBarState;
- (NSMenu *)inspectorShownMenu;
- (NSArray *)inspectorExtras;
- (NSRect)inspectorBarFrame;
@end

@interface MenuInspector : NSObject <MenuInspecting>

+ (instancetype)sharedInspector;

/* Whether the inspector is enabled; noting events costs nothing when not. */
+ (BOOL)isEnabled;

/* Registers the service name when enabled.  Returns NO when disabled or
   when the name is taken. */
- (BOOL)startWithSource:(id<MenuInspectorSource>)source;

/* Notes an event with the monotonic time.  kind is a short word
   ("focus", "state", "menu"); details is a property list. */
- (void)noteEvent:(NSString *)kind details:(NSDictionary *)details;

/* The menu as property lists, without asking delegates to fill submenus,
   so describing never changes a menu.  Public for the unit test. */
+ (NSDictionary *)describeMenu:(NSMenu *)menu;

/* Milliseconds of CLOCK_MONOTONIC: the clock the test runner reads too. */
+ (double)monotonicMilliseconds;

/* Which source gave a menu item: "gnustep" (a GNUstep program over
   Distributed Objects), "toolkitModule" (a GTK or Qt program through the
   toolkit modules), "dbusmenu" (com.canonical.dbusmenu), "gtkMenus"
   (org.gtk.Menus).  The items are noted when the bar's menu is built
   from a source's menus; nothing is kept for an item once it is gone. */
+ (void)noteSource:(NSString *)source forItem:(NSMenuItem *)item;
+ (NSString *)sourceOfItem:(NSMenuItem *)item;

/* describeMenu: for the bar: every top-level menu also says its source,
   "menu" for those no source gave (the system menu, the application menu
   Menu adds).  Public for the unit test. */
+ (NSDictionary *)describeBarMenu:(NSMenu *)menu;

@end

/* Notes an event when the inspector is enabled; a no-op otherwise. */
void MenuInspectorNote(NSString *kind, NSDictionary *details);

/* Notes the source of every top-level item of the menu when the inspector
   is enabled; a no-op otherwise. */
void MenuInspectorNoteSource(NSMenu *menu, NSString *source);
