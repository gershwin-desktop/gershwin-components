/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The freedesktop tray (PLAN "Status items" part 5): what programs tell
 * through the StatusNotifierItem interface, read as plain values, and the
 * watcher's list of items and hosts.  Pure: no bus, no AppKit, so a
 * program's malformed answer is dropped here (MBTrayHost does the
 * talking).  Written from the published StatusNotifierItem and
 * StatusNotifierWatcher specification. */

/* Where an item without a path in its registration serves its
   interface. */
extern NSString *const MBTrayDefaultItemPath;

/* The bus name and object path of a registration: a bus name alone (the
   item at MBTrayDefaultItemPath), an object path alone (the item of the
   registering program, sender), or "name/path" as watchers list them.
   NO when neither makes sense. */
BOOL MBTrayParseAddress(NSString *registered, NSString *sender, NSString **service,
                        NSString **path);

/* "name/path", the form the watcher lists and announces items in. */
NSString *MBTrayItemKey(NSString *service, NSString *path);

/* The autosave name of a tray item with this Id: kept apart from Menu's
   own items, so its place and visibility are its own (STATUS-ITEMS.md). */
NSString *MBTrayAutosaveName(NSString *identifier);

/* The pixmap of pixmaps ([width, height, ARGB data] each, as IconPixmap
   holds them) nearest to size pixels high, the larger of two as near;
   NSNotFound when none is usable. */
NSUInteger MBTrayPixmapIndex(NSArray *pixmaps, NSInteger size);

/* One pixmap's pixels as premultiplied RGBA, the order a bitmap image
   rep takes; the pixmap holds ARGB32 in network byte order.  nil for a
   pixmap whose data does not match its size or that is larger than
   1024 pixels each way. */
NSData *MBTrayPixmapRGBA(NSArray *pixmap, NSInteger *width, NSInteger *height);

/* A file for the icon name: the name itself when it is an absolute path
   to a PNG, else the PNG of that name in the themes below roots (each a
   folder of icon themes, hicolor first, then the others in name order;
   the size folder nearest size wins), then a PNG in a root's flat folder
   or in "pixmaps" beside it.  nil when there is none.  Themes keep
   scalable icons as SVG, which the toolkit does not read. */
NSString *MBTrayIconFile(NSString *name, NSArray *roots, NSInteger size);

/* The icon theme folders of the system: the item's own (themePath, may be
   nil), the user's and those of XDG_DATA_DIRS. */
NSArray *MBTrayIconRoots(NSString *themePath);

typedef NS_ENUM(NSInteger, MBTrayButton) {
    MBTrayButtonLeft = 0,
    MBTrayButtonRight,
    MBTrayButtonMiddle
};

typedef NS_ENUM(NSInteger, MBTrayAction) {
    MBTrayActionNone = 0,
    /* The item's menu (DBusMenu at its Menu path) opens under it. */
    MBTrayActionOpenMenu,
    MBTrayActionActivate,
    MBTrayActionContextMenu,
    MBTrayActionSecondaryActivate
};

/* What a click does: a menu opens on a left or right click when the item
   has one, as for every item of the bar; without one a left click
   activates the item (or asks for its context menu when the item says it
   is only a menu) and a right click asks for its context menu; the middle
   button is the secondary activation. */
MBTrayAction MBTrayClickAction(MBTrayButton button, BOOL hasMenu, BOOL itemIsMenu);

/* An item's properties as GetAll answered them, checked. */
@interface MBTrayItemState : NSObject
+ (instancetype)stateWithProperties:(NSDictionary *)properties;
@property (nonatomic, readonly, copy) NSString *identifier;
@property (nonatomic, readonly, copy) NSString *title;
/* "Passive", "Active" or "NeedsAttention" ("Active" when not said). */
@property (nonatomic, readonly, copy) NSString *status;
@property (nonatomic, readonly, copy) NSString *iconName;
@property (nonatomic, readonly, copy) NSArray *iconPixmaps;
@property (nonatomic, readonly, copy) NSString *attentionIconName;
@property (nonatomic, readonly, copy) NSArray *attentionIconPixmaps;
@property (nonatomic, readonly, copy) NSString *iconThemePath;
/* The tool tip's title, with its description on a second line. */
@property (nonatomic, readonly, copy) NSString *toolTip;
/* The DBusMenu object path; nil when the item has no menu. */
@property (nonatomic, readonly, copy) NSString *menuPath;
@property (nonatomic, readonly) BOOL itemIsMenu;
/* Shown on the bar: every status but Passive. */
@property (nonatomic, readonly) BOOL shown;
/* The icon name and pixmaps the status asks for: the attention icon while
   the item needs attention and has one. */
- (NSString *)shownIconName;
- (NSArray *)shownIconPixmaps;
@end

/* The watcher's bookkeeping: the items registered (in order) and the
   hosts, each with the unique bus name of its program, so all of them go
   when the program leaves the bus. */
@interface MBTrayWatcherList : NSObject
/* Adds the item; NO when it was registered already. */
- (BOOL)addItem:(NSString *)key owner:(NSString *)owner;
- (BOOL)addHost:(NSString *)service owner:(NSString *)owner;
/* The program with this name (unique, or the item's own bus name) left
   the bus: its items go, returned in order. */
- (NSArray *)removeItemsOfName:(NSString *)name;
/* Its hosts go; returns how many. */
- (NSUInteger)removeHostsOfName:(NSString *)name;
- (NSString *)ownerOfItem:(NSString *)key;
@property (nonatomic, readonly, copy) NSArray *items;
@property (nonatomic, readonly) BOOL hasHosts;
@end
