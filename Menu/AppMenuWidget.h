/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * AppMenuWidget - Displays the active application's menu in the global
 * menu bar.  Optimized single-pass update path with coalescing.
 */


#import <AppKit/AppKit.h>
#import "MenuWindowMemory.h"
#import <Foundation/Foundation.h>
#import <X11/Xlib.h>
#import <X11/keysym.h>

#import "MenuBarStateMachine.h"

@class MenuProtocolManager;
@class WindowSwitchContext;

/* Posted whenever setupMenuViewWithMenu: finishes building a fresh top-level
   menu (window switch, application switch, or falling back to the system-
   only menu) - the moment the set of title widths the menu bar's layout
   depends on may have changed.  object is the AppMenuWidget itself. */
extern NSString * const AppMenuWidgetDidRebuildMenuNotification;
/* Posted by X11ShortcutManager when a shortcut it serves chose a menu item;
   the object is that NSMenuItem. */
extern NSString * const MenuShortcutDidChooseItemNotification;

@interface AppMenuWidget : NSView <NSMenuDelegate>

@property (nonatomic, weak) MenuProtocolManager *protocolManager;
@property (nonatomic, strong) NSMenuView *menuView;
@property (nonatomic, copy)   NSString *currentApplicationName;
/* What the bar shows (MenuBarStateMachine.h).  Only the methods that put
   menus on the bar change it. */
@property (nonatomic, readonly) MenuBarState barState;
/* The window whose menus, or added menu, are shown: 0 for none. */
@property (nonatomic, readonly) unsigned long currentWindowId;
/* The menu on the bar; it changes only through the methods below. */
@property (nonatomic, strong, readonly) NSMenu *currentMenu;
/* The program shown, 0 for none or when its window does not say. */
@property (nonatomic, readonly) pid_t currentWindowPID;

/* The system submenu (contains Search, System Preferences, and dynamic application list) */
@property (nonatomic, strong) NSMenu *systemMenu;

/* The reusable system ⌘ submenu.  Built once and cached across every menu-bar
   rebuild: recreating it per switch made each switch tear down the same ~40-menu
   tree, a multi-second 100%-CPU dealloc cascade. */
@property (nonatomic, strong) NSMenu *cachedSystemMenu;

/* The System Preferences submenu inside the Command menu.  It holds one item
   per installed prefPane, populated by populatePrefPanesSubmenu (eagerly, so
   GNUstep auto-enabling does not grey out the parent item). */
@property (nonatomic, strong) NSMenu *systemPrefsSubmenu;
@property (nonatomic, assign) BOOL systemPrefsSubmenuPopulated;

/* Cached tree of .app bundles for the system submenu (rebuilt at most every 30s) */
@property (nonatomic, strong) NSDictionary *cachedAppBundleTree;
@property (nonatomic, assign) NSTimeInterval cachedAppBundleTreeTime;
@property (nonatomic, assign) BOOL systemMenuPopulatedFromCache;

/* Persistent Applications submenu NSMenu.  Built once from the app bundle tree
   and reused across every bar rebuild / focus switch, so switching windows or
   re-opening the ⌘ menu never discards and re-allocates the whole app list
   (which used to cascade through NSMenu/NSMenuItem dealloc and re-stat every
   .app bundle for its icon).  Only rebuilt when the underlying tree changes. */
@property (nonatomic, strong) NSMenu *cachedAppsSubmenu;
/* One icon per application bundle, kept for as long as the widget lives.
   Asking the workspace again decodes the bundle's PNG all over, which for a
   full Applications menu is tens of megabytes per rebuild. */
@property (nonatomic, strong) NSMutableDictionary *appIconCache;
@property (nonatomic, assign) NSTimeInterval lastSystemMenuUpdateTime;

/* What the Menu Items folder held when the system menu last showed it,
   the folder's date then, and the menu it is shown in. */
@property (nonatomic, strong) NSArray *menuItemsEntries;
@property (nonatomic, strong) NSDictionary *menuItemsStamps;
@property (nonatomic, weak) NSMenu *menuItemsShownIn;

/* Coalescing timer for window focus changes */
@property (nonatomic, strong) NSTimer *coalesceTimer;
@property (nonatomic, assign) unsigned long pendingCoalesceWindowId;

/* Waiting for the menus of a window that has none yet: which window, how
   many waits passed, and the timer of the next. */
@property (nonatomic, assign) MenuBarAwait menuAwait;
@property (nonatomic, strong) NSTimer *menuRetryTimer;

/* Cache of windows we've already determined have no menus (30s TTL).
   Avoids wasting time retrying windows that don't export menus. */
@property (nonatomic, strong) MenuWindowMemory *windowsWithoutMenus;

/* Re-entrance guard */
@property (nonatomic, assign) BOOL isInsideHandleFocusChange;

/* ── Public API (compatible with existing callers) ────────────── */

- (void)updateForActiveWindow;
- (void)updateForActiveWindowId:(unsigned long)windowId;
- (void)clearMenu;
// Tell the current app that the menu bar was pressed, as any outside click
// would; repeats for one press are harmless.
- (void)noteMenuBarPressed;
/* Brings the Menu Items folder's part of the system menu up to date if the
   folder changed; for a press on the bar, before the menu is tracked. */
- (void)refreshMenuItemsFolder;
- (void)clearMenuAndHideView;
- (void)displayMenuForWindow:(unsigned long)windowId;
- (void)setupMenuViewWithMenu:(NSMenu *)menu;
- (void)loadMenu:(NSMenu *)menu forWindow:(unsigned long)windowId;
/* The app changed the menu of a window: rebuild if it is still on show and
   something visible changed.  Waits while a menu of the bar is open. */
- (void)reloadMenuAfterAppChangeForWindow:(unsigned long)windowId;
/* The menu of the window shown changed (items added, removed or renamed):
   put it up although its top-level titles may be the same. */
- (void)showChangedMenuOfShownWindow:(NSMenu *)menu;
- (void)loadApplicationMenu:(NSMenu *)menu forPID:(pid_t)pid;
/* Highlights the title for a moment when a shortcut chose an item of its
   menu; only while the menu of that process is shown and no menu is open. */
- (void)blinkTitle:(NSString *)title forPID:(pid_t)pid;
- (void)checkAndDisplayMenuForNewlyRegisteredWindow:(unsigned long)windowId;
/* The program pid told Menu about its application menus. */
- (void)applicationMenusDidChangeForPID:(pid_t)pid;
- (BOOL)isPlaceholderMenu:(NSMenu *)menu;
- (void)closeActiveWindow:(NSMenuItem *)sender;
- (void)sendAltF4ToWindow:(unsigned long)windowId;

/* ── Menu bar layout (title overflow) ──────────────────────────── */

/* Natural (unclipped) width of each top-level item of the menu currently
   built, in display order - measured fresh every time setupMenuViewWithMenu:
   builds a menu, before any overflow folding is applied.  Feed this to
   +[MenuBarLayout layoutForBarWidth:...] to decide how many fit. */
- (NSArray<NSNumber *> *)topLevelItemWidths;

/* Show exactly the first `count` top-level items directly; any items beyond
   that are moved (not copied - their own submenu, target and action travel
   with them) into a single trailing overflow item's submenu instead of
   being pushed off-screen.  Passing the full item count restores normal
   display.  Idempotent: a no-op if the fold already matches. */
- (void)setVisibleTopLevelItemCount:(NSUInteger)count;

/* System submenu actions */
- (void)openSystemPreferences:(NSMenuItem *)sender;
- (void)openApplicationBundle:(NSMenuItem *)sender;
/* Opens the application bundle at path in a process of its own, from the
   main thread, and brings it forward when it runs already without a
   window; the search's Run results use it too. */
- (void)openApplicationAtPath:(NSString *)path;
- (void)openPrefPane:(NSMenuItem *)sender;

/* Populate the System Preferences submenu with one item per installed
   prefPane (lazy: called when the submenu is about to open). */
- (void)populatePrefPanesSubmenu;

/* Build a launcher menu item that also carries a submenu: clicking the item
   performs `action` (targeted at self), and the arrow/hover opens `submenu`
   (may be nil).  `representedObject` is stored for the action.  Shared by the
   Applications folder items and the System Preferences item. */
- (NSMenuItem *)addLauncherItemWithTitle:(NSString *)title
                                  action:(SEL)action
                       representedObject:(id)object
                                 submenu:(NSMenu *)submenu
                                  toMenu:(NSMenu *)menu;

/* Make sure the dynamic Applications submenu (app launchers) is populated so
   it can be searched and displayed even before the Command menu is opened. */
- (void)ensureSystemMenuPopulated;

/* Power actions (shut down / restart / log out) in the Command menu */
- (void)sleepSystem:(NSMenuItem *)sender;
- (void)restart:(NSMenuItem *)sender;
- (void)shutDown:(NSMenuItem *)sender;
- (void)logOut:(NSMenuItem *)sender;
- (void)openFolderInWorkspace:(NSMenuItem *)sender;

/* Debug */
- (void)debugLogCurrentMenuState;
- (void)menuItemClicked:(NSMenuItem *)sender;

@end
