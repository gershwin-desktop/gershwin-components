/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The rules for the Quit item Menu adds for an application whose own menus
 * have none (Chromium's, for one): an application menu named after the
 * program, ending in "Quit <Name>" with Command-Q, which closes the
 * program's windows the way their close buttons do.  Pure, so they are
 * tested without X or any of those programs; MBNormalizeMenu applies them
 * and MBQuitAction does the X part. */

/* The representedObject of the application menu item Menu adds, so a
   rebuild finds and replaces it and comparisons of menus leave it out. */
extern NSString *const MenuQuitAddedMenuMarker;

/* Whether a menu item's label says Quit or Exit (in some languages),
   ignoring mnemonics and a trailing ellipsis; "Exit Full Screen" does not. */
BOOL MenuQuitLabelMeansQuit(NSString *label);

/* Whether the item quits: its label, a GTK quit action, or Command-Q or
   Control-Q without Shift. */
BOOL MenuQuitItemIsQuit(NSMenuItem *item);

/* Whether any item of the menu or its submenus quits, leaving out the
   system menu and the menu Menu added itself. */
BOOL MenuQuitMenuHasQuit(NSMenu *menu);

/* Terminals and Emacs, where Command-Q (Alt-Q) is a key the program
   needs: they get no added Quit. */
BOOL MenuQuitSkipsApplication(NSString *instanceName, NSString *className);

/* Whether Menu adds a Quit for the program of a window record (keys
   "instance", "class" and "gnustep", the window carries _GNUSTEP_WM_ATTR,
   and those MenuQuitFallbackName reads): not for terminals and Emacs, not
   for a window nothing names (MenuQuitFallbackName), and not
   for GNUstep programs, whose menus are their own: one without Quit, such
   as the Workspace, has none on purpose. */
BOOL MenuQuitAddsQuitForRecord(NSDictionary *record);

/* Whether Menu adds an application menu for the program of a window
   record: as MenuQuitAddsQuitForRecord, but terminals and Emacs get one
   too, its Quit without Command-Q (Alt-Q), which they keep for themselves. */
BOOL MenuQuitAddsMenuForRecord(NSDictionary *record);

/* Whether the Quit of the added application menu takes Command-Q
   (Alt-Q).  A terminal or Emacs keeps the key for itself only when it has
   menus of its own; a program without any (xterm) gets it like every
   other, or nothing on the bar would quit it from the keyboard. */
BOOL MenuQuitAddedQuitTakesKey(NSDictionary *record, BOOL programHasMenus);

/* Whether the bar menu holds menus of the program itself, besides the
   items Menu puts in (the system menu, the added application menu). */
BOOL MenuQuitMenuHasProgramMenus(NSMenu *menu);

/* The program's name for the menu title, from its window class:
   "Google-chrome" is "Google Chrome", "com.anthropic.Claude" is "Claude",
   "org.mozilla.firefox" is "Firefox". */
NSString *MenuQuitApplicationName(NSString *className);

/* Which windows Quit closes.  Each record has "window" (NSNumber), "pid"
   (NSNumber, 0 when unknown), "machine" (WM_CLIENT_MACHINE or absent),
   "class", "transient" (a dialog of another window) and "deletable" (the
   window takes WM_DELETE_WINDOW).  front is the record of the window in
   front.  The windows of the same process on the same machine, or of the
   same class when the process is unknown; not dialogs, which close with
   their window and could otherwise cancel a question the program asks,
   and not windows that cannot be asked to close. */
NSArray *MenuQuitWindowsToClose(NSArray *records, NSDictionary *front);

/* The first of the program's own menus in bar: not the system menu, not
   the menu Menu added; nil when there is none. */
NSMenuItem *MenuQuitFirstApplicationMenuItem(NSMenu *bar);

/* Whether a menu title is one of the program's names, ignoring case and
   spaces: "Gimp" for the program of class Gimp, not "File". */
BOOL MenuQuitTitleNamesApplication(NSString *title, NSArray *names);

/* Takes the program's Quit out of menu when it stands there (not in a
   submenu), together with a separator it would leave at the end or next to
   another one.  Returns what was taken, for MenuQuitPutBack, the Quit item
   first (key "item"); nil when the menu has no Quit. */
NSArray *MenuQuitTakeQuitFromMenu(NSMenu *menu);

/* Gives a Quit that was taken Command-Q when it has another key (Alt-F4 of
   Windows programs) or none, and says so: the program does not know that
   key then. */
BOOL MenuQuitGiveQuitKey(NSMenuItem *quit);

/* Puts what MenuQuitTakeQuitFromMenu took back where it was, under the
   label and with the key it had, unless that menu has a Quit again (the program filled it
   anew meanwhile). */
void MenuQuitPutBack(NSArray *taken);

/* The item of menu the program means by title when it reports enabled and
   check states: matched by title, or the Quit taken from that menu, which
   stands elsewhere under a title of Menu's ("Quit Gimp"). */
NSMenuItem *MenuQuitItemWithProgramTitle(NSMenu *menu, NSString *title, NSArray *taken);

/* The title the program gives item: its own, or the one it had before it
   was taken. */
NSString *MenuQuitProgramTitleOfItem(NSMenuItem *item, NSArray *taken);

/* The menu the program has item in: the one it stands in, or the one it was
   taken from. */
NSMenu *MenuQuitProgramMenuOfItem(NSMenuItem *item, NSArray *taken);

/* A window class or bundle name without case, spaces, hyphens and
   underscores, as Workspace's Dock compares them: "brave-origin" and
   "Brave Origin" fold alike. */
NSString *MenuQuitFoldedName(NSString *name);

/* The classes an application's Info.plist declares under GSX11WindowClass
   (a string or an array of strings), which appwrap writes from the desktop
   entry's StartupWMClass: com.anthropic.Claude for Claude.app. */
NSArray *MenuQuitClassHintsInInfo(NSDictionary *info);

/* Folded class -> bundle name ("Claude") for the applications of the list
   make_services writes ("Claude.app" -> path), from each bundle's name and
   its hints (hintsByPath: path -> classes).  Where two bundles fold alike,
   the first by name keeps the class. */
NSDictionary *MenuQuitBundleNamesByClass(NSDictionary *appList, NSDictionary *hintsByPath);

/* The name of the installed bundle a window belongs to by its class or
   else its instance, as the Dock shows it, or nil. */
NSString *MenuQuitBundleNameForWindow(NSString *instanceName, NSString *className,
                                      NSDictionary *namesByClass);

/* Whether a class or executable says nothing of the program: an
   interpreter or runtime (java, python3.13, wine, node), Java's toolkit
   classes (sun-awt-X11-XFramePeer). */
BOOL MenuQuitNameIsGeneric(NSString *name);

/* The program's part of a window title ("Notes - Editor": "Editor"), nil
   when it is too long to be a name. */
NSString *MenuQuitTitleProgramPart(NSString *title);

/* The name of a program that has neither an installed bundle nor a desktop
   entry, from its window record: the class, else the instance, else the
   executable of its process (key "executable", only read for windows of
   this computer), each unless generic; else the window title ("title"). */
NSString *MenuQuitFallbackName(NSDictionary *record);
