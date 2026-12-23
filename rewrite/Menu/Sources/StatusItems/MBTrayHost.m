/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "MBTrayHost.h"
#import "MBTrayModel.h"
#import "MBDBus.h"
#import "MBDBusMenuLayout.h"
#import "MBBarMenuView.h"
#import "MBMenuNode.h"
#import "StatusBarHost.h"
#include <math.h>
#include <unistd.h>

static NSString *const MBWatcherName = @"org.kde.StatusNotifierWatcher";
static NSString *const MBWatcherPath = @"/StatusNotifierWatcher";
static NSString *const MBItemInterface = @"org.kde.StatusNotifierItem";
static NSString *const MBMenuInterface = @"com.canonical.dbusmenu";
static NSString *const MBPropertiesInterface = @"org.freedesktop.DBus.Properties";
static NSString *const MBBusName = @"org.freedesktop.DBus";
/* Icon files looked up, kept until this many. */
enum { MBIconCacheLimit = 64 };

static NSString *const MBWatcherXML =
    @"<!DOCTYPE node PUBLIC \"-//freedesktop//DTD D-BUS Object Introspection 1.0//EN\"\n"
    @"\"http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd\">\n"
    @"<node><interface name=\"org.freedesktop.DBus.Introspectable\">"
    @"<method name=\"Introspect\"><arg name=\"xml_data\" type=\"s\" direction=\"out\"/></method>"
    @"</interface><interface name=\"org.freedesktop.DBus.Properties\">"
    @"<method name=\"Get\"><arg type=\"s\" direction=\"in\"/><arg type=\"s\" direction=\"in\"/>"
    @"<arg type=\"v\" direction=\"out\"/></method>"
    @"<method name=\"GetAll\"><arg type=\"s\" direction=\"in\"/>"
    @"<arg type=\"a{sv}\" direction=\"out\"/></method>"
    @"</interface><interface name=\"org.kde.StatusNotifierWatcher\">"
    @"<method name=\"RegisterStatusNotifierItem\"><arg name=\"service\" type=\"s\" direction=\"in\"/></method>"
    @"<method name=\"RegisterStatusNotifierHost\"><arg name=\"service\" type=\"s\" direction=\"in\"/></method>"
    @"<property name=\"RegisteredStatusNotifierItems\" type=\"as\" access=\"read\"/>"
    @"<property name=\"IsStatusNotifierHostRegistered\" type=\"b\" access=\"read\"/>"
    @"<property name=\"ProtocolVersion\" type=\"i\" access=\"read\"/>"
    @"<signal name=\"StatusNotifierItemRegistered\"><arg type=\"s\"/></signal>"
    @"<signal name=\"StatusNotifierItemUnregistered\"><arg type=\"s\"/></signal>"
    @"<signal name=\"StatusNotifierHostRegistered\"/>"
    @"<signal name=\"StatusNotifierHostUnregistered\"/>"
    @"</interface></node>";

/* One tray item: where it is, what it said, and its status item. */
@interface MBTrayEntry : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *service;
@property (nonatomic, copy) NSString *path;
/* The unique bus name of its program: signals come from it. */
@property (nonatomic, copy) NSString *owner;
@property (nonatomic, strong) MBTrayItemState *state;
@property (nonatomic, strong) NSStatusItem *statusItem;
/* A reading of the properties is under way; another follows it. */
@property (nonatomic, assign) BOOL reading;
@property (nonatomic, assign) BOOL stale;
/* The menu as DBusMenu's GetLayout gave it, of menuPath. */
@property (nonatomic, strong) id layout;
@property (nonatomic, copy) NSString *layoutPath;
@property (nonatomic, assign) BOOL menuReading;
@property (nonatomic, assign) BOOL menuStale;
@property (nonatomic, assign) BOOL gone;
@end

@implementation MBTrayEntry
@end

@implementation MBTrayHost
{
    MBDBus *_bus;
    /* The watcher's own bookkeeping, while Menu provides it. */
    MBTrayWatcherList *_list;
    /* The items this host shows, by key, and their order. */
    NSMutableDictionary *_entries;
    NSMutableArray *_order;
    NSString *_hostName;
    NSMutableDictionary *_iconFiles;
}

- (instancetype)initWithBus:(MBDBus *)bus
{
    self = [super init];
    if (self) {
        _bus = bus;
        _list = [[MBTrayWatcherList alloc] init];
        _entries = [NSMutableDictionary dictionary];
        _order = [NSMutableArray array];
        _iconFiles = [NSMutableDictionary dictionary];
        _hostName = [NSString stringWithFormat:@"org.kde.StatusNotifierHost-%d", (int)getpid()];
    }
    return self;
}

- (void)dealloc
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
}

#pragma mark - Starting

- (void)start
{
    __weak MBTrayHost *weakSelf = self;
    [_bus exportPath:MBWatcherPath handler:^BOOL(MBDBusMessage *call) {
        return [weakSelf handleWatcherCall:call];
    }];
    [_bus addMatch:@{ @"sender": MBBusName, @"interface": MBBusName, @"member": @"NameOwnerChanged" }
           handler:^(MBDBusMessage *signal) {
               [weakSelf nameOwnerChanged:signal.arguments];
           }];
    [_bus addMatch:@{ @"interface": MBItemInterface } handler:^(MBDBusMessage *signal) {
        [weakSelf itemSignal:signal];
    }];
    for (NSString *member in @[ @"LayoutUpdated", @"ItemsPropertiesUpdated" ]) {
        [_bus addMatch:@{ @"interface": MBMenuInterface, @"member": member }
               handler:^(MBDBusMessage *signal) {
                   [weakSelf menuSignal:signal];
               }];
    }
    for (NSString *member in @[ @"StatusNotifierItemRegistered", @"StatusNotifierItemUnregistered" ]) {
        [_bus addMatch:@{ @"interface": MBWatcherName, @"member": member }
               handler:^(MBDBusMessage *signal) {
                   [weakSelf watcherSignal:signal];
               }];
    }
    [_bus requestName:_hostName flags:0x4 reply:nil];
    [self takeWatcher];
}

/* Without waiting in the bus's queue: while another program provides the
   watcher, Menu is one of its hosts and asks again when it goes. */
- (void)takeWatcher
{
    __weak MBTrayHost *weakSelf = self;
    [_bus requestName:MBWatcherName flags:0x4 reply:^(unsigned result) {
        [weakSelf watcherTaken:result == 1 || result == 4];
    }];
}

- (void)watcherTaken:(BOOL)owned
{
    _ownsWatcher = owned;
    if (owned) {
        NSLog(@"MenuNext: serving the status notifier watcher");
        /* Items of a watcher that went stay; they need not register
           again. */
        for (NSString *key in _order) {
            MBTrayEntry *entry = _entries[key];
            [_list addItem:key owner:entry.owner];
        }
        [_list addHost:_hostName owner:_bus.uniqueName];
        [self emit:@"StatusNotifierHostRegistered" key:nil];
        return;
    }
    NSLog(@"MenuNext: another program serves the status notifier watcher; showing its items");
    [_bus call:MBWatcherName path:MBWatcherPath interface:MBWatcherName
        method:@"RegisterStatusNotifierHost" signature:@"s" arguments:@[ _hostName ] reply:nil];
    __weak MBTrayHost *weakSelf = self;
    [_bus call:MBWatcherName path:MBWatcherPath interface:MBPropertiesInterface method:@"Get"
        signature:@"ss" arguments:@[ MBWatcherName, @"RegisteredStatusNotifierItems" ]
         reply:^(MBDBusMessage *reply, NSString *error) {
             id keys = [reply.arguments firstObject];
             if ([keys isKindOfClass:[NSArray class]]) {
                 for (id key in keys) {
                     [weakSelf addItem:key sender:nil owner:nil];
                 }
             }
         }];
}

- (void)emit:(NSString *)member key:(NSString *)key
{
    [_bus emitSignal:MBWatcherPath interface:MBWatcherName member:member
           signature:key != nil ? @"s" : nil arguments:key != nil ? @[ key ] : nil];
}

#pragma mark - The watcher

- (NSDictionary *)watcherProperties
{
    return @{ @"RegisteredStatusNotifierItems": [_list items],
              @"IsStatusNotifierHostRegistered": @([_list hasHosts]),
              @"ProtocolVersion": @0 };
}

- (BOOL)handleWatcherCall:(MBDBusMessage *)call
{
    NSArray *arguments = call.arguments;
    NSString *first = [[arguments firstObject] isKindOfClass:[NSString class]] ? arguments[0] : nil;
    if (!_ownsWatcher) {
        return NO;
    }
    if ([call.interface isEqualToString:@"org.freedesktop.DBus.Introspectable"]
        && [call.member isEqualToString:@"Introspect"]) {
        [call reply:@"s" arguments:@[ MBWatcherXML ]];
        return YES;
    }
    if ([call.interface isEqualToString:MBPropertiesInterface]) {
        NSDictionary *properties = [self watcherProperties];
        if ([call.member isEqualToString:@"GetAll"]) {
            [call reply:@"a{sv}" arguments:@[ properties ]];
            return YES;
        }
        id value = [arguments count] >= 2 ? properties[arguments[1]] : nil;
        if ([call.member isEqualToString:@"Get"] && value != nil) {
            [call reply:@"v" arguments:@[ value ]];
        } else {
            [call replyError:@"org.freedesktop.DBus.Error.InvalidArgs" text:@"no such property"];
        }
        return YES;
    }
    if (call.interface != nil && ![call.interface isEqualToString:MBWatcherName]) {
        return NO;
    }
    if ([call.member isEqualToString:@"RegisterStatusNotifierItem"]) {
        NSString *service = nil;
        NSString *path = nil;
        if (!MBTrayParseAddress(first, call.sender, &service, &path)) {
            [call replyError:@"org.freedesktop.DBus.Error.InvalidArgs" text:@"not an item"];
            return YES;
        }
        [call reply:nil arguments:nil];
        NSString *key = MBTrayItemKey(service, path);
        if ([_list addItem:key owner:call.sender]) {
            [self emit:@"StatusNotifierItemRegistered" key:key];
        }
        [self addItem:key sender:call.sender owner:[service hasPrefix:@":"] ? service : nil];
        return YES;
    }
    if ([call.member isEqualToString:@"RegisterStatusNotifierHost"]) {
        [call reply:nil arguments:nil];
        BOOL had = [_list hasHosts];
        if ([_list addHost:[first length] > 0 ? first : call.sender owner:call.sender] && !had) {
            [self emit:@"StatusNotifierHostRegistered" key:nil];
        }
        return YES;
    }
    return NO;
}

/* Another watcher's announcements, while Menu is only its host. */
- (void)watcherSignal:(MBDBusMessage *)signal
{
    NSString *key = [[signal.arguments firstObject] isKindOfClass:[NSString class]]
        ? signal.arguments[0] : nil;
    if (_ownsWatcher || key == nil) {
        return;
    }
    if ([signal.member isEqualToString:@"StatusNotifierItemRegistered"]) {
        [self addItem:key sender:nil owner:nil];
    } else {
        [self removeEntry:_entries[key]];
    }
}

- (void)nameOwnerChanged:(NSArray *)arguments
{
    if ([arguments count] < 3 || ![arguments[0] isKindOfClass:[NSString class]]
        || ![arguments[2] isKindOfClass:[NSString class]]) {
        return;
    }
    NSString *name = arguments[0];
    BOOL vanished = [arguments[2] length] == 0;
    if ([name isEqualToString:MBWatcherName]) {
        if (vanished && !_ownsWatcher) {
            [self takeWatcher];
        }
        return;
    }
    if (!vanished) {
        return;
    }
    if (_ownsWatcher) {
        for (NSString *key in [_list removeItemsOfName:name]) {
            [self emit:@"StatusNotifierItemUnregistered" key:key];
        }
        if ([_list removeHostsOfName:name] > 0 && ![_list hasHosts]) {
            [self emit:@"StatusNotifierHostUnregistered" key:nil];
        }
    }
    for (NSString *key in [_order copy]) {
        MBTrayEntry *entry = _entries[key];
        if ([entry.owner isEqualToString:name] || [entry.service isEqualToString:name]) {
            [self removeEntry:entry];
        }
    }
}

#pragma mark - Items

/* Shows the item of key: its program's unique name first (signals come
   from it), then its properties. */
- (void)addItem:(NSString *)key sender:(NSString *)sender owner:(NSString *)owner
{
    NSString *service = nil;
    NSString *path = nil;
    if (![key isKindOfClass:[NSString class]] || _entries[key] != nil
        || !MBTrayParseAddress(key, sender, &service, &path)) {
        return;
    }
    MBTrayEntry *entry = [[MBTrayEntry alloc] init];
    entry.key = key;
    entry.service = service;
    entry.path = path;
    _entries[key] = entry;
    [_order addObject:key];
    if (owner != nil) {
        entry.owner = owner;
        [self read:entry];
        return;
    }
    __weak MBTrayHost *weakSelf = self;
    [_bus call:MBBusName path:@"/org/freedesktop/DBus" interface:MBBusName method:@"GetNameOwner"
        signature:@"s" arguments:@[ service ] reply:^(MBDBusMessage *reply, NSString *error) {
            id unique = [reply.arguments firstObject];
            if (entry.gone) {
                return;
            }
            if (![unique isKindOfClass:[NSString class]]) {
                [weakSelf removeEntry:entry];
                return;
            }
            entry.owner = unique;
            [weakSelf read:entry];
        }];
}

- (void)removeEntry:(MBTrayEntry *)entry
{
    if (entry == nil || entry.gone) {
        return;
    }
    entry.gone = YES;
    [_entries removeObjectForKey:entry.key];
    [_order removeObject:entry.key];
    if (entry.statusItem != nil) {
        [[NSStatusBar systemStatusBar] removeStatusItem:entry.statusItem];
        entry.statusItem = nil;
    }
}

- (void)read:(MBTrayEntry *)entry
{
    if (entry.reading) {
        entry.stale = YES;
        return;
    }
    entry.reading = YES;
    entry.stale = NO;
    __weak MBTrayHost *weakSelf = self;
    [_bus call:entry.service path:entry.path interface:MBPropertiesInterface method:@"GetAll"
        signature:@"s" arguments:@[ MBItemInterface ]
         reply:^(MBDBusMessage *reply, NSString *error) {
             entry.reading = NO;
             id properties = [reply.arguments firstObject];
             if (entry.gone) {
                 return;
             }
             if ([properties isKindOfClass:[NSDictionary class]]) {
                 [weakSelf entry:entry read:[MBTrayItemState stateWithProperties:properties]];
             }
             if (entry.stale) {
                 [weakSelf read:entry];
             }
         }];
}

/* The item's own changes: one reading of its properties for any of
   them, however many came meanwhile. */
- (void)itemSignal:(MBDBusMessage *)signal
{
    for (NSString *key in _order) {
        MBTrayEntry *entry = _entries[key];
        if ([entry.owner isEqualToString:signal.sender] && [entry.path isEqualToString:signal.path]
            && [signal.member hasPrefix:@"New"]) {
            [self read:entry];
        }
    }
}

- (NSString *)freeNameFor:(NSString *)identifier
{
    NSString *base = MBTrayAutosaveName(identifier);
    NSString *name = base;
    for (NSUInteger n = 2;; n++) {
        BOOL taken = NO;
        for (MBTrayEntry *other in [_entries allValues]) {
            taken = taken || [[other.statusItem autosaveName] isEqualToString:name];
        }
        if (!taken) {
            return name;
        }
        name = [NSString stringWithFormat:@"%@ %lu", base, (unsigned long)n];
    }
}

- (void)entry:(MBTrayEntry *)entry read:(MBTrayItemState *)state
{
    entry.state = state;
    NSStatusItem *item = entry.statusItem;
    if (item == nil) {
        item = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
        /* Named before anything else, so its saved place and visibility
           are found at once (two of one program get a number). */
        [item setAutosaveName:[self freeNameFor:state.identifier]];
        [item setTarget:self];
        [item setAction:@selector(statusItemClicked:)];
        [item sendActionOn:NSLeftMouseUpMask | NSRightMouseDownMask | NSOtherMouseDownMask];
        entry.statusItem = item;
    }
    NSImage *image = [self imageFor:state];
    NSStatusBarButton *button = [item button];
    if ([button image] != image) {
        [button setImage:image];
    }
    /* Without an icon the title stands in, so the item can be found. */
    NSString *title = image != nil ? @"" : ([state.title length] > 0 ? state.title : state.identifier);
    if (![[button title] isEqualToString:title]) {
        [button setTitle:title];
    }
    if (![[button toolTip] isEqualToString:state.toolTip]) {
        [button setToolTip:state.toolTip];
    }
    /* A Passive item takes no room; its saved visibility stays the
       person's. */
    CGFloat length = state.shown ? NSVariableStatusItemLength : 0.0;
    if ([item length] != length) {
        [item setLength:length];
    }
    if (state.menuPath == nil) {
        entry.layout = nil;
        entry.layoutPath = nil;
    } else if (![state.menuPath isEqualToString:entry.layoutPath]) {
        entry.layout = nil;
        entry.layoutPath = state.menuPath;
        [self readMenu:entry];
    }
}

#pragma mark - Icons

- (CGFloat)iconSize
{
    return MAX(16.0, [[NSStatusBar systemStatusBar] thickness] - 4.0);
}

- (NSInteger)pixelSize
{
    NSScreen *screen = [NSScreen mainScreen];
    CGFloat scale = [screen respondsToSelector:@selector(userSpaceScaleFactor)]
        ? [screen userSpaceScaleFactor] : 1.0;
    return (NSInteger)llround([self iconSize] * MAX(1.0, scale));
}

/* The pixmap nearest the bar's icon size, else the named icon from the
   icon themes, sized as the bar's icons. */
- (NSImage *)imageFor:(MBTrayItemState *)state
{
    NSInteger pixels = [self pixelSize];
    CGFloat size = [self iconSize];
    NSArray *pixmaps = [state shownIconPixmaps];
    NSUInteger index = MBTrayPixmapIndex(pixmaps, pixels);
    NSImage *image = nil;
    if (index != NSNotFound) {
        NSInteger width = 0;
        NSInteger height = 0;
        NSData *rgba = MBTrayPixmapRGBA(pixmaps[index], &width, &height);
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL pixelsWide:width pixelsHigh:height bitsPerSample:8
                     samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace
                         bytesPerRow:width * 4 bitsPerPixel:32];
        memcpy([rep bitmapData], [rgba bytes], [rgba length]);
        image = [[NSImage alloc] initWithSize:NSMakeSize(width, height)];
        [image addRepresentation:rep];
    } else {
        NSString *name = [state shownIconName];
        NSString *cacheKey = [NSString stringWithFormat:@"%@ %ld %@", name, (long)pixels,
                                                        state.iconThemePath ?: @""];
        id file = [name length] > 0 ? _iconFiles[cacheKey] : [NSNull null];
        if (file == nil) {
            if ([_iconFiles count] >= MBIconCacheLimit) {
                [_iconFiles removeAllObjects];
            }
            file = MBTrayIconFile(name, MBTrayIconRoots(state.iconThemePath), pixels)
                ?: (id)[NSNull null];
            _iconFiles[cacheKey] = file;
        }
        if ([file isKindOfClass:[NSString class]]) {
            image = [[NSImage alloc] initWithContentsOfFile:file];
        }
    }
    if (image == nil || [image size].height <= 0) {
        return nil;
    }
    NSSize natural = [image size];
    [image setSize:NSMakeSize(round(natural.width * size / natural.height), size)];
    return image;
}

#pragma mark - Menus

/* The whole menu, and the submenus a program fills only when asked
   (AboutToShow), a level at a time. */
- (void)readMenu:(MBTrayEntry *)entry
{
    if (entry.menuReading) {
        entry.menuStale = YES;
        return;
    }
    entry.menuReading = YES;
    entry.menuStale = NO;
    NSString *path = entry.layoutPath;
    __weak MBTrayHost *weakSelf = self;
    [_bus call:entry.service path:path interface:MBMenuInterface method:@"GetLayout"
        signature:@"iias" arguments:@[ @0, @(-1), @[] ]
         reply:^(MBDBusMessage *reply, NSString *error) {
             NSArray *values = reply.arguments;
             id layout = [values count] >= 2 ? values[1] : nil;
             [weakSelf fill:layout of:entry path:path round:0];
         }];
}

- (void)fill:(id)layout of:(MBTrayEntry *)entry path:(NSString *)path round:(NSUInteger)round
{
    NSArray *holes = layout != nil && round < MBDBusMenuMaxDepth
        ? MBDBusLayoutHoles(layout, MBDBusMenuMaxDepth) : @[];
    if ([holes count] == 0) {
        [self entry:entry readMenu:layout path:path];
        return;
    }
    __block id filled = layout;
    __block NSUInteger outstanding = [holes count];
    __weak MBTrayHost *weakSelf = self;
    MBDBus *bus = _bus;
    NSString *service = entry.service;
    for (NSNumber *hole in holes) {
        [bus call:service path:path interface:MBMenuInterface method:@"AboutToShow" signature:@"i"
            arguments:@[ hole ] reply:^(MBDBusMessage *answer, NSString *error) {
                [bus call:service path:path interface:MBMenuInterface method:@"GetLayout"
                    signature:@"iias" arguments:@[ hole, @(-1), @[] ]
                    reply:^(MBDBusMessage *reply, NSString *layoutError) {
                        NSArray *values = reply.arguments;
                        if ([values count] >= 2) {
                            filled = MBDBusLayoutReplacingChildren(filled, hole, values[1]);
                        }
                        if (--outstanding == 0) {
                            /* A hole still empty stays so: the next round
                               only looks below what came. */
                            [weakSelf fill:filled of:entry path:path round:round + 1];
                        }
                    }];
            }];
    }
}

- (void)entry:(MBTrayEntry *)entry readMenu:(id)layout path:(NSString *)path
{
    entry.menuReading = NO;
    if (entry.gone || ![path isEqualToString:entry.layoutPath]) {
        return;
    }
    if (layout != nil) {
        entry.layout = layout;
    }
    if (entry.menuStale) {
        [self readMenu:entry];
        return;
    }
    [self showMenuOf:entry];
}

/* The menu becomes the status item's, so the host opens it as it opens
   every item's (built again when it changes; the host waits with that
   while it is open).  An empty menu is none: a click then calls the
   item. */
- (void)showMenuOf:(MBTrayEntry *)entry
{
    MBMenuNode *root = entry.layout != nil
        ? MBDBusMenuFromLayout(entry.layout, entry.service, entry.layoutPath, nil) : nil;
    NSMenu *menu = nil;
    if ([root.children count] > 0) {
        menu = MBMenuFromNodes(entry.state.title, root.children, self,
                               @selector(menuItemChosen:));
        /* GNUstep declares every delegate method required; only
           menuWillOpen: is used. */
        [menu setDelegate:(id<NSMenuDelegate>)self];
    }
    [entry.statusItem setMenu:menu];
}

- (void)menuSignal:(MBDBusMessage *)signal
{
    for (NSString *key in _order) {
        MBTrayEntry *entry = _entries[key];
        if (![entry.owner isEqualToString:signal.sender]
            || ![entry.layoutPath isEqualToString:signal.path]) {
            continue;
        }
        NSArray *arguments = signal.arguments;
        if ([signal.member isEqualToString:@"LayoutUpdated"] || entry.layout == nil) {
            [self readMenu:entry];
        } else if ([arguments count] >= 2 && [arguments[0] isKindOfClass:[NSArray class]]
                   && [arguments[1] isKindOfClass:[NSArray class]]) {
            id changed = MBDBusLayoutWithProperties(entry.layout, arguments[0], arguments[1]);
            if (changed != entry.layout) {
                entry.layout = changed;
                [self showMenuOf:entry];
            }
        }
    }
}

/* The host opens an item's menu: the program is told (AboutToShow of
   the root), and a menu it changed is read for the next time, the one at
   hand stays. */
- (void)menuWillOpen:(NSMenu *)menu
{
    for (MBTrayEntry *entry in [_entries allValues]) {
        if ([entry.statusItem menu] != menu) {
            continue;
        }
        __weak MBTrayHost *weakSelf = self;
        [_bus call:entry.service path:entry.layoutPath interface:MBMenuInterface
            method:@"AboutToShow" signature:@"i" arguments:@[ @0 ]
             reply:^(MBDBusMessage *reply, NSString *error) {
                 id needs = [reply.arguments firstObject];
                 if ([needs isKindOfClass:[NSNumber class]] && [needs boolValue] && !entry.gone) {
                     [weakSelf readMenu:entry];
                 }
             }];
    }
}

- (void)menuItemChosen:(NSMenuItem *)sender
{
    MBMenuNode *node = [sender representedObject];
    NSDictionary *token = [node.token isKindOfClass:[NSDictionary class]] ? node.token : nil;
    MBTrayEntry *chosen = nil;
    for (MBTrayEntry *entry in [_entries allValues]) {
        if ([entry.service isEqualToString:token[@"service"]]
            && [entry.layoutPath isEqualToString:token[@"path"]]) {
            chosen = entry;
        }
    }
    if (chosen == nil || ![token[@"id"] isKindOfClass:[NSNumber class]]) {
        return;
    }
    /* Programs renumber their items; the title path finds it again. */
    NSNumber *item = MBDBusLayoutItemAt(chosen.layout, token[@"titles"], token[@"places"])
        ?: token[@"id"];
    [_bus call:chosen.service path:chosen.layoutPath interface:MBMenuInterface method:@"Event"
        signature:@"isvu" arguments:@[ item, @"clicked", @"", @([self eventTime]) ] reply:nil];
}

#pragma mark - Clicks

/* The X server time of the event being handled, as Menu's menus send it
   (a program may refuse to raise a window for an event without one). */
- (uint32_t)eventTime
{
    NSEvent *event = [NSApp currentEvent];
    return event != nil ? (uint32_t)llround([event timestamp] * 1000) : 0;
}

- (MBTrayEntry *)entryOf:(NSStatusItem *)item
{
    for (MBTrayEntry *entry in [_entries allValues]) {
        if (entry.statusItem == item) {
            return entry;
        }
    }
    return nil;
}

/* The status item's action (sent for the left button's release and the
   other buttons' presses): which button it was, and where, in the root
   window's coordinates, as the item's methods take them. */
- (void)statusItemClicked:(id)sender
{
    NSEvent *event = [NSApp currentEvent];
    NSEventType type = [event type];
    NSInteger button = MBTrayButtonLeft;
    if (type == NSRightMouseDown || type == NSRightMouseUp) {
        button = MBTrayButtonRight;
    } else if (type == NSOtherMouseDown || type == NSOtherMouseUp) {
        button = MBTrayButtonMiddle;
    }
    int x = 0;
    int y = 0;
    NSWindow *window = [event window];
    if (window != nil) {
        CGFloat rootHeight = 0;
        for (NSScreen *screen in [NSScreen screens]) {
            rootHeight = MAX(rootHeight, NSMaxY([screen frame]));
        }
        NSRect frame = [window frame];
        x = (int)llround(NSMinX(frame) + [event locationInWindow].x);
        /* Under the bar, where a program puts its own menu. */
        y = (int)llround(rootHeight - NSMinY(frame));
    }
    for (MBTrayEntry *entry in [_entries allValues]) {
        if ([entry.statusItem button] == sender || entry.statusItem == sender) {
            [self click:entry.statusItem button:button x:x y:y];
            return;
        }
    }
}

- (void)click:(NSStatusItem *)item button:(NSInteger)button x:(int)x y:(int)y
{
    MBTrayEntry *entry = [self entryOf:item];
    if (entry == nil) {
        return;
    }
    MBTrayAction action = MBTrayClickAction((MBTrayButton)button, [item menu] != nil,
                                            entry.state.itemIsMenu);
    /* An item's menu is opened by the host, as every item's. */
    if (action == MBTrayActionOpenMenu || action == MBTrayActionNone) {
        return;
    }
    NSString *method = action == MBTrayActionActivate ? @"Activate"
                       : action == MBTrayActionContextMenu ? @"ContextMenu"
                       : @"SecondaryActivate";
    [_bus call:entry.service path:entry.path interface:MBItemInterface method:method
        signature:@"ii" arguments:@[ @(x), @(y) ] reply:nil];
}

- (void)scroll:(NSStatusItem *)item delta:(int)delta horizontal:(BOOL)horizontal
{
    MBTrayEntry *entry = [self entryOf:item];
    if (entry == nil || delta == 0) {
        return;
    }
    [_bus call:entry.service path:entry.path interface:MBItemInterface method:@"Scroll"
        signature:@"is" arguments:@[ @(delta), horizontal ? @"horizontal" : @"vertical" ]
         reply:nil];
}

/* The strip hands the wheel to a status item's target that takes it
   (MBStatusItemsHost.h); a notch is 120, as programs count. */
- (void)statusItem:(NSStatusItem *)item scrollWheel:(NSEvent *)event
{
    BOOL horizontal = [event deltaY] == 0 && [event deltaX] != 0;
    CGFloat delta = horizontal ? [event deltaX] : [event deltaY];
    [self scroll:item delta:(int)lround(delta * 120) horizontal:horizontal];
}

- (NSArray *)statusItems
{
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *key in _order) {
        NSStatusItem *item = [_entries[key] statusItem];
        if (item != nil) {
            [items addObject:item];
        }
    }
    return items;
}

@end
