/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#include <X11/Xlib.h>
#include <sys/types.h>

@class MBDBus;
@class MBMenuNode;
@class MBDBusMenuSource;

extern NSString *const MBDBusMenuRegistrarName;

typedef NS_ENUM(NSInteger, MBDBusMenuEventKind) {
    /* A program's menus for a window: a new reading, or changed items. */
    MBDBusMenuEventMenu,
    /* The window's registration went (UnregisterWindow, or another program
       registered the window id). */
    MBDBusMenuEventUnregister,
    /* The program left the bus: every registration of the client goes. */
    MBDBusMenuEventClientGone
};

/* One thing a program told Menu, shaped like MBNativeEvent so the core
   treats both alike; never changed. */
@interface MBDBusMenuEvent : NSObject
@property (nonatomic, readonly) MBDBusMenuEventKind kind;
@property (nonatomic, readonly) unsigned long window;
/* The program's unique bus name (":1.42"), or the bus name of a
   registration whose program has not answered yet. */
@property (nonatomic, readonly, copy) NSString *client;
/* The program's pid as the bus reports it; 0 when it does not say. */
@property (nonatomic, readonly) pid_t pid;
/* Menu: the program's menus as one root (its title is the layout root's
   label, usually ""), MBNormalizeProgramMenu's input. */
@property (nonatomic, readonly, strong) MBMenuNode *menu;
@end

@protocol MBDBusMenuSourceDelegate <NSObject>
/* On the main thread, in the order the events happened. */
- (void)dbusMenuSource:(MBDBusMenuSource *)source didReceive:(MBDBusMenuEvent *)event;
@end

/* The DBusMenu source (ARCHITECTURE.md section 4): programs that export
 * their menus over com.canonical.dbusmenu (Electron, Chromium, Firefox,
 * KDE and GTK programs with appmenu modules) register their windows with
 * the registrar Menu serves (com.canonical.AppMenu.Registrar, taken over
 * from another owner as the old Menu does, Q145).  Each registration is
 * read once (GetLayout, the empty submenus filled with AboutToShow, Q156)
 * and again only when the program says it changed (LayoutUpdated,
 * ItemsPropertiesUpdated) or registers again; a program that leaves the
 * bus takes its registrations along (NameOwnerChanged, Q161).  Nothing is
 * polled.  The one fallback is for programs that register before they
 * export (Q155), since exporting sends nothing on the bus: a refused
 * reading is asked again when the bus name gets an owner, every 0.05 s
 * while the window is in front (for at most lateExportWait each time it
 * comes forward, so a program that never exports is not asked for ever),
 * and otherwise after 0.2, 0.4, 0.8, 1.6 and 3.2 s, then no more.
 * Everything runs on the main run loop with the bus (MBDBus). */
@interface MBDBusMenuSource : NSObject

- (instancetype)initWithBus:(MBDBus *)bus;

@property (nonatomic, weak) id<MBDBusMenuSourceDelegate> delegate;
/* The main run loop modes the retries and the X thread's answers run in
   (default: the default mode). */
@property (nonatomic, copy) NSArray *runLoopModes;
/* Runs a command on the X thread (MBXThread's -perform:); nil: the source
   reads and writes no X properties.  What a command finds comes back to
   the main thread by itself. */
@property (nonatomic, copy) void (^xCommand)(void (^command)(Display *display));
/* Whether Menu owns the registrar name now (the inspector may show it). */
@property (nonatomic, readonly) BOOL ownsRegistrar;
/* How long a window in front whose menu is not exported yet is read every
   0.05 s after it came forward (default 10 s; the tests shorten it). */
@property (nonatomic, assign) NSTimeInterval lateExportWait;

/* Asks for the registrar name, serves it, follows the signals, and tells
   programs on the root window that global menus are served (Q138). */
- (void)start;

/* A window without menus came forward (MBCore's request): a registration
   not read yet is read now, and a window that never registered is read
   from its X properties (Q152). */
- (void)requestMenuForWindow:(unsigned long)window;

/* The window in front changed (every focus report, 0 for none).  A
   registration of it whose menu is not exported yet is read at once and
   then every 0.05 s while it stays in front, for at most lateExportWait;
   coming forward again starts that wait again (Q155, R1). */
- (void)windowCameForward:(unsigned long)window;

/* Sends Event "clicked" for item (signature isvu, Q142) with the X server
   time of the choice (Q164), to the program that has window's
   registration now; the item is looked up again by its title path, since
   programs renumber their items (Q162). */
- (void)activate:(MBMenuNode *)item forWindow:(unsigned long)window timestamp:(uint32_t)timestamp;

/* A submenu is about to open (Q168): the program is told with AboutToShow
   and the "opened" event, as some fill it on the one (Electron, Qt) and
   some on the other (Firefox), and given a moment to change it; its items
   are read again and the new menus come as an event before this returns.
   A program that does not answer holds this up for 0.5 s once, then not
   for 10 s; the submenu keeps what it had. */
- (void)openSubmenu:(MBMenuNode *)submenu forWindow:(unsigned long)window;
/* It was closed: the "closed" event. */
- (void)closeSubmenu:(MBMenuNode *)submenu forWindow:(unsigned long)window;

/* The search reads a submenu that has not been opened: AboutToShow, and
   its items read again when the program says they changed or there are
   none; the new menus come as an event, later. */
- (void)aboutToShow:(MBMenuNode *)submenu forWindow:(unsigned long)window;

/* The window is gone (DestroyNotify). */
- (void)windowGone:(unsigned long)window;

@end

/* On the X thread.  The root window properties programs check before they
   export a global menu (Q138): _KDE_GLOBAL_MENU_AVAILABLE,
   _UNITY_GLOBAL_MENU, _UNITY_SUPPORTED, and the menu atoms merged into the
   window manager's _NET_SUPPORTED (never replacing it). */
void MBDBusMenuAnnounce(Display *display);

/* On the X thread.  A text property of a window (at most 1 KiB), nil
   without one. */
NSString *MBDBusMenuWindowText(Display *display, unsigned long window, const char *name);

/* On the X thread.  A window's _KDE_NET_WM_APPMENU_SERVICE_NAME and
   _KDE_NET_WM_APPMENU_OBJECT_PATH (at most 1 KiB each); NO when one is
   missing. */
BOOL MBDBusMenuReadWindowProperties(Display *display, unsigned long window,
                                    NSString **service, NSString **path);
