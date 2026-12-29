/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

/* How the Keyboard preference pane puts a layout onto the running X server,
 * shared with gershwin-apply-settings so the layout the user chose is put
 * back the same way at every login.  Built as libKeyboardBackend
 * (Libraries/KeyboardBackend) under ARC; objects handed out are autoreleased
 * from the caller's point of view. */
@interface KeyboardBackend : NSObject

/* The setxkbmap binary, or nil when none is installed. */
+ (NSString *)findSetxkbmap;

/* Clears all XKB options first, because setxkbmap -option only ever adds to
 * the options already loaded; an empty variant or options string is left
 * out.  On failure *error holds setxkbmap's stderr. */
+ (BOOL)applyLayout:(NSString *)layout
            variant:(NSString *)variant
            options:(NSString *)options
          setxkbmap:(NSString *)setxkbmapPath
              error:(NSString **)error;

/* ISO keyboards with Command and Option keys have the key left of 1 and
 * the key left of Z swapped against PC ISO boards, and the XKB model for
 * them (applealu_iso) does not remap the two. */
+ (BOOL)needsISOKeySwapForKeyboardType:(NSString *)keyboardType commandKeyboard:(BOOL)commandKeyboard;
+ (BOOL)applyISOKeySwap;

/* Keyboards with Command and Option keys put Command where PC keyboards
 * have Alt and the other way round; the XKB option that swaps the two
 * keys makes the key next to the space bar the Command key, as printed. */
extern NSString *const KeyboardBackendCommandKeyboardOption;

/* Whether the input devices the Linux kernel lists (the text of
 * /proc/bus/input/devices) include a keyboard with Command keys: one whose
 * maker has USB vendor id 05ac, or Bluetooth vendor id 004c. */
+ (BOOL)inputDevicesListCommandKeyboard:(NSString *)devices;
/* The same, adding one line per keyboard and its verdict to log. */
+ (BOOL)inputDevicesListCommandKeyboard:(NSString *)devices log:(NSMutableArray *)log;

/* The same for the plug and play strings of FreeBSD's keyboard drivers
 * (dev.ukbd.N.%pnpinfo, dev.hkbd.N.%pnpinfo). */
+ (BOOL)keyboardPnpInfoListsCommandKeyboard:(NSArray *)pnpInfos;

/* Whether such a keyboard is attached now.  NO where the system does not
 * say (OpenBSD). */
+ (BOOL)commandKeyboardAttached;
/* The same, adding one line per keyboard and its verdict to log, so the
 * login screen can show why it chose the Command key it did. */
+ (BOOL)commandKeyboardAttachedLog:(NSMutableArray *)log;

/* Whether login sets the Command key up for an attached keyboard with
 * Command keys: only when the user never decided in the Keyboard pane, so
 * the pane's checkbox always wins. */
+ (BOOL)shouldSetUpCommandKeyboardWithSaved:(NSDictionary *)saved
                                   attached:(BOOL)attached;

/* Adds the Command key option to what the X server runs, leaving layout,
 * variant and the other options alone. */
+ (BOOL)applyCommandKeyboardOption;

/* The layouts XKB knows, read from rules/base.lst: layout code -> human
 * description.  *variantsByLayout (optional) receives layout code -> array of
 * {code, description} dictionaries.  Empty when no base.lst is installed. */
+ (NSDictionary *)availableLayouts:(NSDictionary **)variantsByLayout;

/* The same read from the text of a base.lst, nil giving empty results. */
+ (NSDictionary *)layoutsFromBaseList:(NSString *)contents variants:(NSDictionary **)variantsByLayout;

/* The user's saved choice (the KeyboardPreferences domain), which
 * gershwin-apply-settings puts back at login; empty when none was saved. */
+ (NSDictionary *)savedPreferences;

/* What the X server uses right now, as setxkbmap -query reports it (keys
 * such as layout, variant, options, model); empty when setxkbmap is missing. */
+ (NSDictionary *)currentXkbSettings;

/* The same read from the text setxkbmap -query printed. */
+ (NSDictionary *)xkbSettingsFromQueryOutput:(NSString *)output;

/* Remembers layout and variant for the next login and leaves the other saved
 * keys (options, keyboard type, Command keyboard flag) as the Keyboard pane wrote them. */
+ (void)persistLayout:(NSString *)layout variant:(NSString *)variant;

/* The layouts the user chose to have in the menu bar's Keyboard menu, each a
 * {layout, variant (optional)} dictionary, saved with the other keyboard
 * preferences so the pane and the menu extra agree. */
+ (NSArray *)menuLayouts;
+ (void)setMenuLayouts:(NSArray *)menuLayouts;
+ (BOOL)menuLayouts:(NSArray *)menuLayouts containLayout:(NSString *)layout variant:(NSString *)variant;

/* Shows the keyboard status item again, in Menu's saved settings, when at
 * least two layouts are chosen for the menu and it was saved as hidden (as
 * earlier versions saved it while there was one layout), and tells a running
 * Menu.  With fewer the item takes no room by itself. */
+ (void)syncKeyboardMenuExtraWithMenuLayouts;

/* Posted (distributed) whenever the saved layout or the menu layouts change,
 * so the menu extra in the running Menu follows the preference pane at once. */
extern NSString *const KeyboardBackendPreferencesDidChangeNotification;

/* The saved-preferences key that says the keyboard has Command and Option
 * keys. Its stored name predates this wording and stays, so settings saved
 * by earlier versions still load. */
extern NSString *const KeyboardBackendCommandKeyboardKey;
+ (void)announcePreferencesChange;

@end
